{
  lib,
  pkgs,
  config,
}:
let
  disk = config.disko.devices.disk;
  parts = disk.os.content.partitions;
  crypt = parts.luks.content;
  dirs = map (entry: entry.directory) config.environment.persistence."/persistent".directories;
  require = condition: message: lib.assertMsg condition "homelab: ${message}";
in
assert require (builtins.attrNames disk == [ "os" ]) "only the OS disk may be formatted";
assert require (
  disk.os.device == "/dev/disk/by-id/ata-SAMSUNG_MZNLN256HCHP-000L7_S20GNAAH126006"
) "wrong destructive disk";
assert require (parts.ESP.size == "2G" && crypt.name == "crypted") "wrong EFI/LUKS layout";
assert require (
  builtins.attrNames crypt.content.subvolumes == [
    "@home"
    "@nix"
    "@persistent"
    "@ssd-storage"
    "@swap"
  ]
) "wrong subvolumes";
assert require (crypt.content.subvolumes."@swap".swap.swapfile.size == "8G") "wrong swap size";
assert require (
  config.fileSystems."/".fsType == "tmpfs" && builtins.elem "size=2G" config.fileSystems."/".options
) "root must be bounded tmpfs";
assert require (
  config.fileSystems."/home".fsType == "btrfs"
  && config.fileSystems."/srv/ssd-storage".fsType == "btrfs"
) "persistent home/data missing";
assert require (config.boot.resumeDevice == "") "hibernation must stay disabled";
assert require (
  config.networking.hostName == "homelab" && config.system.stateVersion == "26.05"
) "wrong host identity";
assert require (
  config.users.users.sebe.uid == 1000
  && config.users.users.sebe.hashedPasswordFile == "/persistent/secrets/sebe-password-hash"
) "administrator hash file missing";
assert require (
  !config.users.mutableUsers && config.security.sudo.wheelNeedsPassword
) "password sudo/immutable users required";
assert require (config.nix.settings.trusted-users == [ "root" ]) "only root may bypass Nix store signature checks";
assert require (
  config.services.openssh.settings.PermitRootLogin == "no"
  && !config.services.openssh.settings.PasswordAuthentication
  && !config.services.openssh.settings.KbdInteractiveAuthentication
) "SSH must be key-only without root login";
assert require (
  config.networking.firewall.enable
  && !config.services.xserver.enable
  && !config.virtualisation.docker.enable
  && !config.virtualisation.podman.enable
) "unexpected desktop/OCI or disabled firewall";
assert require (
  (builtins.elem "/var/lib/colord" dirs) == config.services.colord.enable
) "colord persistence must follow service";
assert require (
  config.boot.lanzaboote.enable
  && config.boot.lanzaboote.measuredBoot.enable
  &&
    config.boot.lanzaboote.measuredBoot.pcrs == [
      0
      4
      7
    ]
) "managed measured boot missing";
assert require (
  config.boot.lanzaboote.configurationLimit == 4
  && !config.boot.lanzaboote.allowUnsigned
  && !config.boot.lanzaboote.autoEnrollKeys.enable
  && !config.boot.lanzaboote.measuredBoot.autoCryptenroll.enable
) "unsafe boot enrollment/signing";
assert require (
  config.boot.initrd.network.ssh.port == 2222
  && config.boot.initrd.network.ssh.hostKeys == [ "/persistent/secrets/initrd/ssh_host_ed25519_key" ]
) "wrong early SSH identity";
assert require (
  builtins.elem "/var/lib/pcrlock.d" dirs
  && lib.hasPrefix "/persistent/" config.boot.lanzaboote.measuredBoot.pcrlockPolicy
) "TPM policy must survive atomic replacement";
assert require (lib.all
  (
    name:
    builtins.elem "/var/lib/pcrlock.d" (
      lib.toList (config.systemd.services.${name}.unitConfig.RequiresMountsFor or [ ])
    )
  )
  [
    "systemd-pcrlock-firmware-code"
    "systemd-pcrlock-secureboot-policy"
    "systemd-pcrlock-secureboot-authority"
  ]
) "PCR writers must wait for their persistent measurement mount";
assert require (
  config.boot.zfs.extraPools == [ "9917250713661770942" ]
  && !config.boot.zfs.forceImportRoot
  && !config.boot.zfs.forceImportAll
) "only nonforced tank import allowed";
assert require (
  config.fileSystems."/srv/data".device == "/dev/disk/by-uuid/a7e2ea2a-5d03-4478-9a28-0429ae8ebe2f"
  && builtins.elem "nofail" config.fileSystems."/srv/data".options
) "wrong or boot-blocking data mount";
assert require (
  config.services.nfs.server.enable
  && !config.services.nfs.server.createMountPoints
  && config.services.nfs.server.exports == ""
) "NFS must use verified runtime exports";
assert require (
  config.services.nfs.server.mountdPort == 4002
  && config.services.nfs.server.statdPort == 4000
  && config.services.nfs.server.lockdPort == 4001
  && builtins.elem "/var/lib/nfs" dirs
) "RPC ports/state missing";
assert require (lib.all
  (
    port:
    !(builtins.elem port config.networking.firewall.allowedTCPPorts)
    && !(builtins.elem port config.networking.firewall.allowedUDPPorts)
  )
  [
    111
    2049
    4000
    4001
    4002
  ]
) "NFS must not open global firewall ports";
assert require (
  config.services.jellyfin.enable
  && !config.services.jellyfin.openFirewall
  && config.services.navidrome.enable
  && !config.services.navidrome.openFirewall
  && config.services.navidrome.settings.MusicFolder == "/srv/ssd-storage/music"
  && config.services.navidrome.settings.Address == "127.0.0.1"
) "native media listeners/libraries wrong";
assert require (
  builtins.elem "/var/lib/jellyfin" dirs && builtins.elem "/var/lib/navidrome" dirs
) "media state must persist";
assert require (
  config.containers.teddycloud.ephemeral
  && config.containers.teddycloud.hostAddress == null
  && config.containers.teddycloud.localAddress == null
) "Teddy must not add a primary veth gateway";
assert require (
  config.containers.teddycloud.extraVeths.tc-web.hostAddress == "10.233.11.1/32"
  && config.containers.teddycloud.extraVeths.tc-web.localAddress == "10.233.11.2/32"
  && config.containers.teddycloud.macvlans == [ "enp2s0" ]
) "wrong Teddy proxy/device links";
assert require (
  config.containers.teddycloud.bindMounts."/var/lib/teddycloud".hostPath
  == "/persistent/var/lib/teddycloud"
  && config.users.users.teddycloud.uid == 990
  && config.containers.teddycloud.config.users.users.teddycloud.uid == 990
) "Teddy state/ownership mismatch";
assert require (
  lib.all (port: !(builtins.elem port config.networking.firewall.allowedTCPPorts)) [
    80
    443
    4533
    8096
  ]
) "HTTPS/backends must not open global firewall ports";
assert require (lib.all (a: a.assertion) config.assertions) (
  lib.concatMapStringsSep "; " (a: a.message) (builtins.filter (a: !a.assertion) config.assertions)
);
pkgs.writeText "homelab-config-check" "All homelab evaluation assertions passed.\n"
