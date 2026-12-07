{ lib, pkgs, ... }:
{
  imports = [
    ./disko.nix
    ./hardware.nix
    ./boot.nix
    ./storage.nix
    ./media.nix
    ./teddycloud.nix
  ];

  nixpkgs.hostPlatform = "x86_64-linux";
  nixpkgs.config.rocmSupport = lib.mkForce false;
  networking.hostName = "homelab";
  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";
  system.stateVersion = "26.05";

  sebe.impermanence.enable = true;
  users.mutableUsers = false;
  users.users.root.hashedPassword = "!";
  users.users.sebe = {
    isNormalUser = true;
    uid = 1000;
    group = "users";
    extraGroups = [ "wheel" ];
    hashedPasswordFile = "/persistent/secrets/sebe-password-hash";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIARDUSJe+7l/6PKYcXQyFyoMYeZE7s/zGIbtoXmZfB7y sebe@blade15"
    ];
  };
  security.sudo.wheelNeedsPassword = true;
  nix.settings.trusted-users = lib.mkForce [ "root" ];
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };
  services.tailscale.enable = true;
  services.fstrim.enable = true;
  services.journald.extraConfig = "SystemMaxUse=512M";
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  environment.systemPackages = with pkgs; [
    git
    vim
  ];
}
