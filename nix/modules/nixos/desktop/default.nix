{
  config,
  lib,
  pkgs,

  inputs,
  ...
}:
let
  cfg = config.sebe.desktop;

  hyprctl = "${pkgs.unstable.hyprland}/bin/hyprctl";

  # Post-resume recovery script — called by hypridle's after_sleep_cmd.
  # Uses absolute Nix store paths so it works in hypridle's minimal systemd
  # environment (which lacks bash, brightnessctl, logger, etc. on PATH).
  resume-script = pkgs.writeShellScript "hypr-resume" ''
    # monitor_toggle.sh calls hyprctl/jq/grep by name; without this it sees no
    # monitors and falls back to "monitor state unavailable" on every resume.
    export PATH="${
      lib.makeBinPath [
        pkgs.unstable.hyprland
        pkgs.jq
        pkgs.gnugrep
        pkgs.coreutils
      ]
    }:$PATH"

    log() { ${pkgs.util-linux}/bin/logger -t "hypr-resume" "$*"; }

    log "=== Post-resume recovery starting ==="

    # 1. Prevent hypridle from re-suspending while we recover.
    #    systemd-inhibit forks to background; the inhibit lock lasts 60s.
    ${pkgs.systemd}/bin/systemd-inhibit --what=idle:sleep --who="resume.sh" \
      --why="Post-suspend recovery" --mode=block sleep 60 &
    log "Idle/sleep inhibited for 60s"

    # 2. Restore brightness (in case brightnessctl saved a dim state)
    ${pkgs.brightnessctl}/bin/brightnessctl -r 2>/dev/null || true

    # 3. Check lid state
    LID_STATE_FILE="/proc/acpi/button/lid/LID0/state"
    LID_OPEN=true
    if [[ -r "$LID_STATE_FILE" ]] && ! ${pkgs.gnugrep}/bin/grep -q "open" "$LID_STATE_FILE"; then
      LID_OPEN=false
    fi
    log "Lid state: $( [[ "$LID_OPEN" == true ]] && echo open || echo closed )"

    # 4. Helper: check if an enabled external output exists
    has_external_output() {
      ${hyprctl} monitors all -j 2>/dev/null \
        | ${pkgs.jq}/bin/jq -e '[.[] | select(.name != "eDP-1" and .disabled == false)] | length > 0' \
        >/dev/null 2>&1
    }

    # 5. Lid-aware recovery
    if [[ "$LID_OPEN" == true ]]; then
      # Lid open: enable internal display immediately, run monitor policy
      ${hyprctl} eval "hl.monitor({ output = 'eDP-1', mode = 'preferred', position = '-1440x0', scale = 'auto' })" 2>/dev/null || true
      log "Internal display force-enabled (lid open)"
      ${pkgs.bash}/bin/bash ~/.config/hypr/scripts/monitor_toggle.sh
      log "monitor_toggle.sh completed (immediate)"

      # Poll for dock output in background — reapply policy if it appears
      (
        for i in $(seq 1 24); do  # 24 × 250ms = 6s
          sleep 0.25
          if has_external_output; then
            log "External output detected after ''${i}×250ms, reapplying monitor policy"
            ${pkgs.bash}/bin/bash ~/.config/hypr/scripts/monitor_toggle.sh
            exit 0
          fi
        done
      ) &
    else
      # Lid closed: poll for external output before doing anything
      log "Lid closed, polling for external output (max 6s)"
      FOUND=false
      for i in $(seq 1 24); do  # 24 × 250ms = 6s
        if has_external_output; then
          log "External output detected after ''${i}×250ms"
          FOUND=true
          break
        fi
        sleep 0.25
      done

      if [[ "$FOUND" == true ]]; then
        ${pkgs.bash}/bin/bash ~/.config/hypr/scripts/monitor_toggle.sh
        log "monitor_toggle.sh completed (external output ready)"
      else
        # Fallback: enable internal display as last resort
        log "No external output after 6s, enabling internal display as fallback"
        ${hyprctl} eval "hl.monitor({ output = 'eDP-1', mode = 'preferred', position = '-1440x0', scale = 'auto' })" 2>/dev/null || true
        ${pkgs.bash}/bin/bash ~/.config/hypr/scripts/monitor_toggle.sh
        log "monitor_toggle.sh completed (fallback)"
      fi
    fi

    log "=== Post-resume recovery finished ==="
  '';

  # Force DRM connector reprobe. USB-C DP alt mode disconnects are not always
  # detected by the kernel, leaving a stale "connected" state in sysfs and
  # Hyprland rendering to a ghost monitor. The reprobe updates sysfs, and the
  # udevadm trigger fires a uevent so Hyprland's DRM backend picks up the
  # change. Shared between the automatic post-suspend hook below and the
  # on-demand rescue service (SUPER+SHIFT+M).
  drm-connector-reprobe = pkgs.writeShellScript "drm-connector-reprobe" ''
    for connector in /sys/class/drm/card*-DP-*/status /sys/class/drm/card*-HDMI-*/status; do
      echo "detect" > "$connector" 2>/dev/null || true
    done
    ${pkgs.systemd}/bin/udevadm trigger --action=change --subsystem-match=drm
  '';

  # On-demand rescue for a wedged USB-C DP Alt Mode / UCSI PD controller
  # (e.g. after a live dock disconnect, not just resume-from-suspend, which
  # `powerManagement.resumeCommands` already covers). Rebinds the ucsi_acpi
  # platform driver and reprobes DRM connectors. Started via
  # `systemctl start drm-reprobe-rescue.service`, bound to SUPER+SHIFT+M.
  drm-reprobe-rescue-script = pkgs.writeShellScript "drm-reprobe-rescue" ''
    log() { ${pkgs.util-linux}/bin/logger -t "drm-reprobe-rescue" "$*"; }

    log "=== DRM/UCSI rescue starting ==="

    ucsi_dev=""
    for dev in /sys/bus/platform/drivers/ucsi_acpi/USBC*; do
      [ -e "$dev" ] || continue
      ucsi_dev=$(basename "$dev")
      break
    done

    if [ -n "$ucsi_dev" ]; then
      log "Rebinding UCSI ACPI device: $ucsi_dev"
      echo "$ucsi_dev" > /sys/bus/platform/drivers/ucsi_acpi/unbind 2>/dev/null || log "unbind failed (continuing)"
      sleep 1
      echo "$ucsi_dev" > /sys/bus/platform/drivers/ucsi_acpi/bind 2>/dev/null || log "bind failed (continuing)"
    else
      log "No bound UCSI ACPI device found under ucsi_acpi driver, skipping rebind"
    fi

    log "Reprobing DRM connectors"
    ${drm-connector-reprobe}

    log "=== DRM/UCSI rescue finished ==="
  '';

in
{
  # Stable 26.05 only ships DMS 1.4.6 (no Lua Hyprland config, pre-2.0 plugin
  # API); take the renamed dux-shell module from unstable instead.
  disabledModules = [ "programs/wayland/dms-shell.nix" ];
  imports = [ "${inputs.nixpkgs-unstable}/nixos/modules/programs/wayland/dux-shell.nix" ];

  options.sebe.desktop = {
    enable = lib.mkEnableOption "install graphical desktop environment";
  };

  config = lib.mkIf cfg.enable {
    # Enable the X11 windowing system.
    services.xserver.enable = true;

    # Enable touchpad support (enabled default in most desktopManagers).
    services.libinput.enable = true;

    # default to Wayland for chromium/electron apps
    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    programs.hyprland = {
      enable = true;
      withUWSM = true;
      xwayland.enable = true;
      package = pkgs.unstable.hyprland;
      portalPackage = pkgs.unstable.xdg-desktop-portal-hyprland;
    };

    # Override the uwsm compositor entry to use start-hyprland
    # The upstream module uses /run/current-system/sw/bin/Hyprland which
    # triggers a warning from Hyprland about not using start-hyprland
    programs.uwsm.waylandCompositors.hyprland = {
      binPath = lib.mkForce "/run/current-system/sw/bin/start-hyprland";
      prettyName = "Hyprland";
      comment = "Hyprland compositor managed by UWSM";
    };

    programs.xwayland = {
      enable = true;
      package = pkgs.unstable.xwayland;
    };

    # fix localctl xkb layout listing
    services.xserver.exportConfiguration = true;

    programs.hyprlock = {
      enable = true;
      package = pkgs.unstable.hyprlock;
    };

    # bluetooth gui and applet
    services.blueman.enable = true;

    # walker application launcher + elephant backend
    systemd.user.services.walker = {
      description = "Walker application launcher";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      path = [ pkgs.unstable.elephant ];
      serviceConfig = {
        Restart = "always";
        RestartSec = 5;
        ExecStart = "${pkgs.unstable.walker}/bin/walker --gapplication-service";
      };
    };

    # Wrapper script reads the full user session PATH (set up by UWSM) before
    # starting elephant, so it can find and launch all apps (system, home-manager,
    # flatpak). NixOS's auto-generated PATH in the unit file is too minimal.
    systemd.user.services.elephant = {
      description = "Elephant application launcher backend";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      serviceConfig = {
        Restart = "always";
        RestartSec = 10;
        ExecStart = toString (
          pkgs.writeShellScript "elephant-wrapper" ''
            eval "$(${pkgs.systemd}/bin/systemctl --user show-environment | ${pkgs.gnugrep}/bin/grep ^PATH=)"
            exec ${pkgs.unstable.elephant}/bin/elephant "$@"
          ''
        );
      };
    };

    # Emote's first invocation starts its daemon; wait for it before opening the picker.
    systemd.user.services.emote = {
      description = "Emote emoji picker";
      partOf = [ "graphical-session.target" ];
      serviceConfig = {
        Type = "dbus";
        BusName = "com.tomjwatson.Emote";
        ExecStart = lib.getExe pkgs.unstable.emote;
      };
    };

    # TODO: nerdshade, lule,
    services.upower.enable = true;

    # With the lid closed, logind suspends as soon as no external display is
    # enabled (e.g. the monitor drops into standby). Respect sleep inhibitors
    # there so stay-awake holds.
    services.logind.settings.Login.LidSwitchIgnoreInhibited = false;
    programs.dconf.enable = true;
    services.udisks2.enable = true;
    services.gvfs.enable = true;

    # show samba shares in nautilus
    services.samba-wsdd = {
      enable = true;
      discovery = true;
    };

    programs.gnome-disks = {
      enable = true;
    };

    services.gnome.sushi.enable = true;

    # Dux Shell: bar, notifications, OSD and polkit agent. Settings are
    # GUI-managed but stowed (stow/dot-config/dms); hypridle/hyprlock/hyprpaper/hyprsunset stay.
    programs.dux-shell = {
      enable = true;
      package = pkgs.unstable.dux-shell;
      quickshell.package = pkgs.unstable.quickshell;
      systemd.enable = true;
    };
    systemd.user.services.dms.environment.DMS_HIDE_TRAYIDS = "blueman";

    # oo7: desktop-agnostic Secret Service (org.freedesktop.secrets), unlocked
    # at greetd login. Hand-rolled from unstable's services.oo7 because stable
    # 26.05 has no pam oo7 option. ponytail: switch to services.oo7 +
    # security.pam.services.greetd.oo7.enable once on 26.11.
    systemd.packages = [ pkgs.unstable.oo7-server ];
    systemd.user.services.oo7-daemon.wantedBy = [ "default.target" ];
    security.wrappers.oo7-daemon = {
      owner = "root";
      group = "root";
      capabilities = "cap_ipc_lock=ep";
      source = "${pkgs.unstable.oo7-server}/libexec/oo7-daemon";
    };
    xdg.portal.extraPortals = [ pkgs.unstable.oo7-portal ];
    security.pam.services.greetd.rules =
      let
        rules = config.security.pam.services.greetd.rules;
        pam_oo7 = "${pkgs.unstable.oo7-pam}/lib/security/pam_oo7.so";
      in
      {
        # pam_unix is "sufficient" and ends the stack, so prompt early
        # (optional) and stash the password for pam_oo7, like upstream does.
        auth.unix-early = {
          order = rules.auth.unix.order - 20;
          control = "optional";
          modulePath = rules.auth.unix.modulePath;
          settings.nullok = false;
        };
        auth.oo7 = {
          order = rules.auth.unix.order - 10;
          control = "optional";
          modulePath = pam_oo7;
        };
        session.oo7 = {
          order = rules.session.systemd.order + 10;
          control = "optional";
          modulePath = pam_oo7;
          settings.auto_start = true;
        };
      };

    # hyprland ecosystem services managed via home-manager
    home-manager.sharedModules = [
      {
        services.hypridle = {
          enable = true;
          package = pkgs.unstable.hypridle;
          settings = {
            general = {
              lock_cmd = "pidof hyprlock || hyprlock";
              before_sleep_cmd = "loginctl lock-session";
              after_sleep_cmd = "${resume-script}";
              inhibit_sleep = 3; # lock notify mode - wait for hyprlock to signal locked before sleep
            };
            listener = [
              {
                timeout = 150; # 2.5min
                # Absolute path: hypridle's listener commands run with a
                # minimal PATH that doesn't include brightnessctl otherwise
                # (observed as "brightnessctl: command not found" in the journal).
                on-timeout = "${pkgs.brightnessctl}/bin/brightnessctl -s set 10";
                on-resume = "${pkgs.brightnessctl}/bin/brightnessctl -r";
              }
              {
                timeout = 300; # 5min
                on-timeout = "loginctl lock-session";
              }
              {
                timeout = 330; # 5.5min
                on-timeout = "hyprctl eval 'hl.dispatch(hl.dsp.dpms(\"off\"))'";
                on-resume = "${pkgs.brightnessctl}/bin/brightnessctl -r";
              }
              {
                timeout = 450; # 7.5min
                # logind ignores a user's own sleep inhibitors for that user's
                # suspend requests, so stay-awake must be checked here.
                on-timeout = "systemctl --user is-active -q stay-awake || systemctl suspend";
              }
            ];
          };
        };

        # Blocks suspend only; hypridle still dims, locks and turns the screen off.
        # Toggled by ~/.local/bin/stay-awake (DMS stayAwake bar plugin).
        systemd.user.services.stay-awake = {
          Unit.Description = "Block suspend to keep the OpenCode server reachable";
          Service.ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep --mode=block --who=stay-awake --why='Keep OpenCode server up' ${pkgs.coreutils}/bin/sleep infinity";
        };

        services.hyprpaper = {
          enable = true;
          package = pkgs.unstable.hyprpaper;
          settings = {
            ipc = true;
            splash = false;
            wallpaper = [
              {
                monitor = "";
                path = "~/current_wallpaper.jpg";
              }
            ];
          };
        };

        services.hyprsunset = {
          enable = true;
          package = pkgs.unstable.hyprsunset;
        };
      }
    ];

    environment.systemPackages = with pkgs.unstable; [
      foot
      inputs.hex.packages.${stdenv.hostPlatform.system}.default

      elephant
      app2unit
      wmname # Java/XWayland compatibility for non-reparenting window managers
      inputs.hyprcap.packages.${stdenv.hostPlatform.system}.default
      walker
      socat # needed to listen to hyprland event socket from bash
      brightnessctl
      playerctl
      bluetui
      pwvucontrol # pipewire control
      overskride # bluetooth control
      grim # grab images from wayland compositor
      slurp # select regions in wayland compositor
      jq # needed by hyprcap
      libnotify # needed by hyprcap for notifications
      nwg-look # gsettings editor
      adwaita-icon-theme
      oo7 # secret-tool replacement for the oo7 keyring

      loupe # gnome photo viewer
      papers # gnome pdf viewer
      baobab # gnome disk analyzer
      showtime # gnome totem replacement
      vlc
      gnome-font-viewer
      gnome-characters
      gnome-maps
      resources
      mission-center
      tidal-hifi
      decibels
      file-roller
      gnome-calculator
      gnome-text-editor
      # evince
      simple-scan
      nautilus # gnome file manager
      snapshot # gnome camera
      gnome-disk-utility
      weather
      dconf-editor # GTK settings
      pkgs.sebe.gnome-control-center-patched
      emote
      termusic
      # Wine with full support (32+64 bit, GStreamer for audio/video decoding)
      pkgs.wineWow64Packages.stagingFull
      winetricks
      # Proton launcher for running Windows games outside Steam
      umu-launcher
      rsgain
      inputs.peek-a-meet.packages.${pkgs.stdenv.hostPlatform.system}.default

      hyprpicker
      rose-pine-cursor
      rose-pine-hyprcursor
      inputs.hyprqt6engine.packages.${stdenv.hostPlatform.system}.default

      pkgs.sebe.hyprpaper-random
    ];

    services.speechd.enable = true;

    # bpfland honors nice weights
    services.ananicy = {
      enable = true;
      package = pkgs.ananicy-cpp;
      rulesProvider = pkgs.ananicy-rules-cachyos;
      # cgroup moves fail under systemd's hierarchy and only spam the log
      settings = {
        apply_cgroup = false;
        cgroup_realtime_workaround = lib.mkForce false;
      };
      extraRules = [
        {
          name = "peek-a-meet";
          nice = -5;
        }
      ];
    };

    # Force DRM connector reprobe on resume from suspend (see
    # drm-connector-reprobe above for why).
    powerManagement.resumeCommands = ''
      ${drm-connector-reprobe}
    '';

    # On-demand rescue for a wedged USB-C DP Alt Mode / UCSI PD controller,
    # e.g. after a live dock disconnect while awake (see
    # drm-reprobe-rescue-script above). Manual-only: started via
    # `systemctl start drm-reprobe-rescue.service` (SUPER+SHIFT+M), not
    # wanted by any target.
    systemd.services.drm-reprobe-rescue = {
      description = "Rebind UCSI driver and reprobe DRM connectors (stuck USB-C DP Alt Mode rescue)";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${drm-reprobe-rescue-script}";
      };
    };
  };
}
