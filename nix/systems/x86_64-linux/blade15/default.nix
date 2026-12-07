{
  inputs,
  lib,
  pkgs,

  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    ./swapfile.nix
    ./graphics.nix
    ./flatpak.nix
    ./backups.nix
    "${inputs.nixpkgs-unstable}/nixos/modules/services/networking/nordvpn.nix"
  ];

  # Use the systemd-boot EFI boot loader.
  boot.loader.efi = {
    efiSysMountPoint = "/efi";
    canTouchEfiVariables = true;
  };
  boot.loader.systemd-boot.enable = lib.mkDefault true;

  boot.plymouth.enable = true;

  # xanmod: prebuilt in cache.nixos.org; its performance-governor default is
  # overridden by TLP (sebe.powersaving)
  boot.kernelPackages = pkgs.linuxPackages_xanmod_latest.extend (
    self: super: {
      # ponytail: nixpkgs apfs 0.3.20 fails on kernel 7.2; drop once nixpkgs ships >= 0.3.22
      apfs = super.apfs.overrideAttrs {
        version = "0.3.22-${self.kernel.version}";
        src = pkgs.fetchFromGitHub {
          owner = "linux-apfs";
          repo = "linux-apfs-rw";
          rev = "v0.3.22";
          hash = "sha256-yefZl/QHB5sj0571W6MTxshUxkMvPRbDBcTC8kyMBgk=";
        };
      };
    }
  );
  system.modulesTree = [
    (lib.getOutput "modules" pkgs.linuxPackages_xanmod_latest.kernel)
  ];

  # use sched_ext
  services.scx = {
    enable = true;
    scheduler = "scx_bpfland";
  };

  # SSD needs TRIM
  services.fstrim.enable = true;

  # Remote deployments reach this cache through a reverse SSH tunnel.
  services.nix-serve = {
    enable = true;
    bindAddress = "127.0.0.1";
  };

  fileSystems."/mnt/homelab-ssd" = {
    device = "100.64.86.81:/srv/ssd-storage";
    fsType = "nfs";
    options = [
      "rw"
      "vers=4.2"
      "resvport"
      "nofail"
      "x-systemd.automount"
      "x-systemd.idle-timeout=5min"
      "x-systemd.mount-timeout=15s"
    ];
  };

  networking.hostName = "blade15";
  networking.networkmanager = {
    enable = true;
    wifi.powersave = true;
    plugins = with pkgs; [
      networkmanager-openvpn
    ];
  };

  services.nordvpn = {
    enable = true;
    package = pkgs.unstable.nordvpn;
  };
  # The unstable NordVPN manual section is absent from stable's redirect table.
  documentation.nixos.checkRedirects = false;
  networking.firewall.checkReversePath = "loose";
  environment.persistence."/persistent".directories = [
    {
      directory = "/var/lib/nordvpn";
      user = "nordvpn";
      group = "nordvpn";
      mode = "0750";
    }
  ];

  # Set your time zone.
  time.timeZone = "Europe/Berlin";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    useXkbConfig = true; # use xkb.options for tty.
  };

  # Use kmscon
  # services.kmscon = {
  #   enable = true;
  #   fonts = [ { name = "Jetbrains Mono"; package = pkgs.jetbrains-mono; } ];
  #   extraConfig = ''
  #     font-size=14
  #     font-dpi=144
  #   '';
  # };

  users.mutableUsers = false;
  users.users.root.hashedPasswordFile = "/persistent/secrets/root-password-hash";

  users.groups = {
    storage = { };
    plugdev = { };
  };
  users.users.sebe = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "input"
      "uinput"
      "networkmanager"
      "nordvpn"
      "lp"
      "scanner"
      "plugdev"
      "cdrom"
      "adbusers"
      "openrazer"
      "storage"
      "gamemode"
      "vboxusers"
      "wireshark"
      "dialout"
    ];
    hashedPasswordFile = "/persistent/secrets/sebe-password-hash";
  };

  programs.zsh.enable = true;

  # enable wireshark
  programs.wireshark = {
    enable = true;
    usbmon.enable = true;
  };

  # enable virtualbox
  virtualisation.virtualbox.host = {
    enable = true;
    package = pkgs.unstable.virtualbox;
    # enableKvm = true;
    # addNetworkInterface = false;
  };

  # my own modules
  sebe = {
    cdburning.enable = true;
    desktop.enable = true;
    desktop-essentials.enable = true;
    font-config.enable = true;
    gaming.enable = true;
    greeter.enable = true;
    impermanence.enable = true;
    kanata.enable = true;
    powersaving = {
      enable = true;
      diskDevices = "nvme-NVMe_CA5-8D512_0021044000VT nvme-Samsung_SSD_970_EVO_Plus_2TB_S4J4NM0R801122Z";
    };
    docker.enable = true;
    private-dns.enable = true;
    secureboot.enable = true;
  };

  # List packages installed in system profile. To search, run:
  environment.systemPackages =
    with pkgs;
    [
      tectonic
    ]
    ++ [
      pkgs.sebe.neovim-patched
    ]
    ++ (with pkgs.unstable; [
      vim
      git
      git-crypt
      usbutils
      # os setup/debug
      ntfs3g
      gparted
      exfatprogs
      # Terminal setup
      ghostty
      tmux
      zed-editor
      pkgs.wezterm
      # language support
      hunspell
      hunspellDicts.en_US
      hunspellDicts.de_DE
      # media / document tools
      imagemagick
      ffmpeg-full
      pngquant
      ocrmypdf
      # GUI Apps
      easyeffects
      kodi
      # kikit addons dropped: they pull in insecure pybars3 (CVE-2026-119716)
      pkgs.unstable.kicad
      freecad
      # stuff for tinkering
      rpiboot
      # this flakes packages
      pkgs.sebe.razer-cli
      pkgs.sebe.bt-dualboot
      pkgs.sebe.export-ble-infos
      # pkgs.sebe.ryujinx
    ]);

  # link zsh completions, so they are available globally TODO: same for fish/bash?
  environment.pathsToLink = [ "/share/zsh" ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # Enable the OpenSSH daemon.
  services.openssh = {
    enable = true;
  };

  virtualisation.docker.storageDriver = "btrfs";

  hardware.openrazer = {
    enable = true;
    # useless on laptop, leads to no backlight in dm after suspend
    devicesOffOnScreensaver = false;
  };

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "24.05"; # Did you read the comment?
}
