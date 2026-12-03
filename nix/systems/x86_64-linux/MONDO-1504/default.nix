{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./disko-config.nix
    ./hardware-configuration.nix
    # ./swapfile.nix
    ./graphics.nix
    # ./powersaving.nix
    ./flatpak.nix
    # ./backups.nix
  ];

  hardware.enableRedistributableFirmware = true;

  # Use the lanzaboote EFI boot loader.
  boot.loader.efi = {
    efiSysMountPoint = "/boot";
    canTouchEfiVariables = true;
  };

  # lanzaboote replaces systemd-boot
  boot.loader.systemd-boot.enable = lib.mkDefault true;
  # lanzaboote uses this, 5 is big enough for the framework
  boot.loader.systemd-boot.consoleMode = "5";

  # boot.plymouth.enable = true;

  boot.tmp = {
    useTmpfs = true;
    tmpfsSize = "4G";
  };

  # for TPM based LUKS decryption we need systemd
  boot.initrd.systemd.enable = true;

  # xanmod: prebuilt in cache.nixos.org; its performance-governor default is
  # overridden by TLP (sebe.powersaving)
  boot.kernelPackages = pkgs.linuxPackages_xanmod_latest;
  boot.extraModulePackages = [ ];

  # use sched_ext; bpfland favors interactive tasks
  services.scx = {
    enable = true;
    scheduler = "scx_bpfland";
    # prefer Zen 5c efficiency cores on battery, Zen 5 cores on AC (follows power profile)
    extraArgs = [
      "-m"
      "auto"
    ];
  };

  # Custom fan control for Framework laptop - quieter fan curves
  hardware.fw-fanctrl = {
    enable = true;
    config = {
      defaultStrategy = "lazy";
    };
  };

  # SSD needs TRIM
  services.fstrim.enable = true;

  # Firmware updates via fwupd (BIOS, EC, PD controllers, etc.)
  services.fwupd = {
    enable = true;
    package = pkgs.unstable.fwupd;
  };

  networking.hostName = "MONDO-1504";
  networking.networkmanager = {
    enable = true;
    wifi.powersave = true;
  };

  hardware.amdgpu = {
    opencl.enable = true; # enable rocm
    initrd.enable = true; # early KMS
  };

  # DDC/CI monitor control via D-Bus (brightness, contrast for external monitors).
  # Wire up i2c + ddcutil-service manually instead of services.ddccontrol, which
  # unconditionally loads ddcci_backlight (a kernel driver we don't use and that
  # doesn't exist in the CachyOS kernel).
  hardware.i2c.enable = true;
  services.dbus.packages = [ pkgs.unstable.ddcutil-service ];
  systemd.packages = [ pkgs.unstable.ddcutil-service ];

  # Set your time zone.
  time.timeZone = "Europe/Berlin";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    useXkbConfig = true; # use xkb.options for tty.
  };

  users.mutableUsers = false;
  users.users.root.initialHashedPassword = "$6$7Sq/gCE9D0uBEAlt$QJJS0FCjeIk0dFyQi7MnZIm7nKZ4wYbubjNmCvFA5JqJa8Mzmgv2gCGY7UXDXSoEJPwBTL9cQNBkwrz2LzquJ.";

  users.groups = {
    storage = { };
    plugdev = { };
  };
  users.users.sebe = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [
      "adbusers"
      "dialout"
      "docker"
      "input"
      "kvm"
      "lp"
      "networkmanager"
      "plugdev"
      "render"
      "scanner"
      "storage"
      "uinput"
      "video"
      "wheel"
      config.hardware.i2c.group
    ];
    initialHashedPassword = "$6$.7TC31zU0p1OfOH2$b7.CZMpPB.X6YFZMR5akKaEhDTlUPnUJc.gXmv1GqnVV528RuQKvqCp0sRTUk/ZXo.eofNBD9QUup6s9adyXI/";
  };

  programs.zsh.enable = true;

  # my own modules
  sebe = {
    desktop.enable = true;
    desktop-essentials.enable = true;
    font-config.enable = true;
    greeter.enable = true;
    impermanence.enable = true;
    kanata.enable = true;
    powersaving = {
      enable = true;
      diskDevices = "nvme-WD_BLACK_SN7100_1TB_25235H806572";
    };
    private-dns.enable = true;
    secureboot.enable = true;
    ollama = {
      enable = true;
      backend = "rocm";
      rocmOverrideGfx = "11.5.1"; # AMD Radeon 890M (gfx1150)
    };
    caddy = {
      enable = true;
      services.ollama.port = 11434;
    };
    docker.enable = true;
    oom-protection.enable = true;
  };

  programs._1password = {
    enable = true;
    package = pkgs.unstable._1password-cli;
  };

  programs._1password-gui = {
    enable = true;
    package = pkgs.unstable._1password-gui;
    # Certain features, including CLI integration and system authentication support,
    # require enabling PolKit integration on some desktop environments (e.g. Plasma).
    polkitPolicyOwners = [ "sebe" ];
  };

  # List packages installed in system profile. To search, run:
  environment.systemPackages = [
    pkgs.sebe.neovim-patched
  ]
  ++ (with pkgs.unstable; [
    vim
    git
    git-crypt
    # os setup/debug
    ddcutil-service
    fwupd
    usbutils
    lm_sensors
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
    vial
    vdu_controls
    # this flakes packages
    # ROCm tools for GPU monitoring
    pkgs.rocmPackages.rocm-smi
    pkgs.rocmPackages.rocminfo
    # AMD Ryzen AI NPU
    pkgs.sebe.xrt
    pkgs.sebe.xrt-plugin-amdxdna
    pkgs.sebe.fastflowlm
  ]);

  # XDNA driver needs to lock large DMA buffers for NPU communication
  systemd.settings.Manager.DefaultLimitMEMLOCK = "infinity";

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

  services.tailscale.extraSetFlags = [ "--hostname=mondo" ];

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
  system.stateVersion = "25.11"; # Did you read the comment?
}
