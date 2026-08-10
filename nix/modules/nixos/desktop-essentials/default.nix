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

    services.tailscale.enable = true;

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
