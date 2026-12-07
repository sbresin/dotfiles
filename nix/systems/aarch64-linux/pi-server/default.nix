{
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ./disko-config.nix
    ./pi-hole-container.nix
  ];

  boot = {
    # CM4 UEFI boot; firmware supplies the carrier-specific, patched device tree.
    kernelPackages = lib.mkDefault pkgs.linuxPackages;
    initrd.availableKernelModules = [
      "nvme"
      "usbhid"
      "usb_storage"
      "pcie-brcmstb"
      "reset-raspberrypi"
      "dwc2"
    ];
  };
  # Do not replace firmware overlays, disabled eMMC, or per-device Ethernet data.
  hardware.deviceTree.name = null;

  sebe.impermanence.enable = true;
  environment.persistence."/persistent".directories = [
    {
      directory = "/var/lib/systemd/timesync";
      user = "systemd-timesync";
      group = "systemd-timesync";
      mode = "0755";
    }
  ];

  boot.kernelParams = [
    "console=ttyS0,115200n8" # uart
    "console=tty0" # last receives kernel logs
    "nomodeset"
  ];

  boot.supportedFilesystems = lib.mkForce [
    "vfat"
    "btrfs"
    "tmpfs"
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = false;
  boot.loader.systemd-boot.installDeviceTree = false;

  # Set your time zone.
  time.timeZone = "Europe/Berlin";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    keyMap = "us";
  };

  hardware.i2c.enable = true;

  networking = {
    hostName = "pi-server"; # Define your hostname.
    # TODO: still get eth0....
    usePredictableInterfaceNames = true;
    useDHCP = false;
    useNetworkd = true;
    firewall.enable = true;
    nameservers = [
      "1.1.1.1"
      "1.0.0.1"
    ];
  };

  # To be able to call containers from the host, it is necessary
  # to create a macvlan for the host as well.
  networking.macvlans.mv-eth0-host = {
    interface = "eth0";
    mode = "bridge";
  };
  networking.interfaces.eth0.ipv4.addresses = lib.mkForce [ ];

  systemd.network = {
    enable = true;
    # Match the onboard driver, not a name or MAC that firmware/udev may change.
    links."10-cm4-ethernet" = {
      matchConfig.Driver = "bcmgenet";
      linkConfig = {
        NamePolicy = "";
        Name = "eth0";
        MACAddressPolicy = "none";
        # Native address observed in the working firmware-configured generation.
        MACAddress = "d8:3a:dd:b6:a7:8d";
      };
    };
    # silly fix for the service failing on nixos rebuild
    # wait-online.enable = lib.mkForce false;
    networks = {
      # don't use the physical interface directly
      "45-eth0" = {
        matchConfig.Name = "eth0";
        linkConfig.RequiredForOnline = "carrier";
        networkConfig = {
          MACVLAN = "mv-eth0-host";
          DHCP = "no";
          IPv6AcceptRA = false;
          LinkLocalAddressing = "no";
          MulticastDNS = false;
          LLMNR = false;
        };
      };
      # setup macvlan for the host
      "50-mv-eth0-host" = {
        matchConfig.Name = "mv-eth0-host";
        linkConfig.RequiredForOnline = "routable";
        networkConfig = {
          BindCarrier = "eth0";
          DHCP = "no";
          Address = [
            "192.168.178.2/24"
          ];
          Gateway = "192.168.178.1";
        };
      };
    };
  };

  services.openssh.enable = true;
  fileSystems."/persistent".neededForBoot = true;

  users.mutableUsers = false;
  users.users.root.hashedPasswordFile = "/persistent/secrets/root-password-hash";
  users.users.sebe = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "docker"
    ];
    hashedPasswordFile = "/persistent/secrets/sebe-password-hash";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIARDUSJe+7l/6PKYcXQyFyoMYeZE7s/zGIbtoXmZfB7y sebe@blade15"
    ];
  };

  programs.zsh.enable = true;

  environment.systemPackages = with pkgs; [
    neovim
    i2c-tools
  ];

  nixpkgs.hostPlatform = "aarch64-linux";
  system.stateVersion = "25.05";
}
