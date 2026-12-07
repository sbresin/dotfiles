{
  config,
  lib,
  pkgs,
  ...
}:
let
  unlock = pkgs.writeShellScript "homelab-unlock" ''
    exec /bin/systemd-tty-ask-password-agent --watch
  '';
in
{
  sebe.secureboot.enable = true;
  boot.lanzaboote = {
    configurationLimit = 4;
    allowUnsigned = false;
    measuredBoot = {
      enable = true;
      pcrs = [
        0
        4
        7
      ];
      # Direct persistent path: pcrlock atomically replaces the policy file.
      # A file bind mount would either block rename or retain the old inode.
      pcrlockPolicy = "/persistent/var/lib/systemd/pcrlock.json";
    };
  };
  environment.persistence."/persistent".directories = [ "/var/lib/pcrlock.d" ];
  systemd.services = lib.mkIf config.boot.lanzaboote.measuredBoot.enable (
    lib.genAttrs
      [
        "systemd-pcrlock-firmware-code"
        "systemd-pcrlock-secureboot-policy"
        "systemd-pcrlock-secureboot-authority"
      ]
      (_: {
        unitConfig.RequiresMountsFor = [ "/var/lib/pcrlock.d" ];
      })
    // {
      systemd-pcrlock-make-policy = {
        after = [ "systemd-tmpfiles-setup.service" ];
        unitConfig.RequiresMountsFor = [
          "/persistent/var/lib/systemd"
          "/var/lib/pcrlock.d"
        ];
      };
    }
  );
  systemd.tmpfiles.rules = [
    "d /persistent/var/lib/systemd 0700 root root -"
    "d /persistent/secrets 0700 root root -"
    "d /persistent/secrets/initrd 0700 root root -"
  ];
  boot.initrd = {
    availableKernelModules = [
      "r8169"
      "tpm_crb"
      "tpm_tis"
    ];
    systemd = {
      network = {
        enable = true;
        networks."20-lan" = config.systemd.network.networks."20-lan";
      };
      users.root.shell = unlock;
      storePaths = [
        unlock
        "${config.systemd.package}/bin/systemd-tty-ask-password-agent"
      ];
    };
    network.ssh = {
      enable = true;
      port = 2222;
      authorizedKeys = config.users.users.sebe.openssh.authorizedKeys.keys;
      hostKeys = [ "/persistent/secrets/initrd/ssh_host_ed25519_key" ];
    };
  };
}
