{
  config,
  lib,
  pkgs,

  ...
}:
let
  cfg = config.sebe.desktop-essentials;
in
{
  options.sebe.desktop-essentials = {
    enable = lib.mkEnableOption "install/setup essentials for desktop systems";
  };

  config = lib.mkIf cfg.enable {
    # needed for cross compiling aarch64 system configs
    boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

    # Configure keymap in X11
    services.xserver.xkb = {
      layout = "us";
      variant = "altgr-weur";
      options = "eurosign:e,caps:escape_shifted_capslock";
    };

    # allow to directly execute Appimages
    programs.appimage = {
      enable = true;
      binfmt = true;
      # Longshot's controller helper needs SDL3 outside the game's sandbox.
      package = pkgs.appimage-run.override { extraPkgs = pkgs: [ pkgs.sdl3 ]; };
    };

    # Enable CUPS to print documents.
    services.printing = {
      enable = true;
      # add hp printer drivers
      drivers = with pkgs; [ hplip ];
      # enable virtual pdf printer
      cups-pdf.enable = true;
    };
    # Enable Scanner support
    hardware.sane.enable = true;

    # Enable Avahi for IPP network printing
    services.avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };

    # nsncd has no cache, so nixpkgs' resolvconf hook restarting it on every
    # resolv.conf change is pointless and trips the start limit during boot.
    networking.resolvconf.extraConfig = lib.mkIf config.services.nscd.enableNsncd "libc_restart=true";

    # open ports for Packet
    networking.firewall = {
      allowedTCPPorts = [ 9300 ];
      allowedUDPPorts = [
        5353
        5355
      ];
    };

    # Enable sound through pipewire
    services.pulseaudio.enable = false;
    services.pipewire = {
      enable = true;
      # Use patched pipewire with SBC-XQ bitpool config support (only for the service,
      # not globally, to avoid rebuilding all pipewire-dependent packages like sushi)
      package = pkgs.sebe.pipewire-sbc-xq;
      pulse.enable = true;
      alsa.enable = true;
      wireplumber = {
        enable = true;
        # The bluez5 SPA plugins (including the SBC codec that negotiates
        # bitpool) are loaded by wireplumber, not by the pipewire daemon.
        # wireplumber resolves them from the pipewire it was built against, so
        # without this override it loads the unpatched plugins and silently
        # ignores bluez5.a2dp.sbc-xq.bitpool.* below.
        package = pkgs.wireplumber.override { pipewire = pkgs.sebe.pipewire-sbc-xq; };
        configPackages = [
          (pkgs.writeTextDir "share/wireplumber/wireplumber.conf.d/10-bluez.conf" ''
            monitor.bluez.properties = {
              bluez5.enable-sbc-xq = true
              bluez5.default.rate = 44100
              bluez5.a2dp.sbc-xq.bitpool.dual-channel = 52
              # Only register endpoints where this machine PLAYS audio / acts as
              # the phone-side gateway. Without a local A2DP Sink endpoint, bluez
              # never advertises an A2DP Sink SDP record, so dual-role headphones
              # (Bose QC) cannot pick the host as the *receiving* side. On bluez
              # 5.86 that inverted pairing left sink->state stuck in CONNECTING
              # and every a2dp-sink connect failed with EBUSY
              # (bluez/bluez#2280, #2381; connect ordering fixed upstream in 5.87,
              # but this also covers device-initiated reconnects).
              # Cost: laptop can't receive A2DP from a phone or act as a headset
              # (hsp_hs/hfp_hf).
              bluez5.roles = [ a2dp_source hsp_ag hfp_ag ]
            }
          '')
        ];
      };
    };

    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings = {
        General = {
          # Enable Bluetooth battery reporting
          Experimental = true;
        };
      };
      input = {
        General = {
          # expose HID devices, should be default but somehow didn't work without
          UserspaceHID = true;
          ClassicBondedOnly = true;
          # auto disconnect after 10 minutes
          IdleTimeout = 600;
        };
      };
    };

    # needed by pipewire
    security.rtkit.enable = true;

    services.tailscale = {
      enable = true;
      package = pkgs.unstable.tailscale;
    };

    # Tailnet-only HTTPS for the OpenCode web UI (port set via `opencode service set port`)
    systemd.services.tailscale-serve-opencode = {
      # after tailscaled-set so the cert is issued for the final hostname
      after = [
        "tailscaled.service"
        "tailscaled-set.service"
      ];
      wants = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];
      # tailscaled may not be connected yet at boot or right after a restart
      # ("netMap is nil"), so wait for it. Type=simple so the wait never
      # blocks boot or activation when offline.
      serviceConfig = {
        Type = "simple";
        Restart = "on-failure";
        RestartSec = 5;
      };
      script = ''
        ${lib.getExe config.services.tailscale.package} wait
        ${lib.getExe config.services.tailscale.package} serve reset
        ${lib.getExe config.services.tailscale.package} serve --bg --https=443 http://127.0.0.1:49374
      '';
    };

    environment.systemPackages = with pkgs.unstable; [
      packet # android QuickSync
      wiremix
      bitwarden-cli
      # TODO overwrite old electron_39 EOL
      # bitwarden-desktop
      # Desktop apps (migrated from Flatpak)
      pdfarranger
      libreoffice
      inkscape
      vscodium
      gimp-with-plugins
      pied
    ];

    boot.extraModprobeConfig = ''
      options hid_apple swap_opt_cmd=1
    '';

    services.udev.packages = [
      pkgs.sebe.vial-udev-rules
    ];
  };
}
