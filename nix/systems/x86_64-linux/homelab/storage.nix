{
  config,
  lib,
  pkgs,
  ...
}:
let
  guard = pkgs.writeShellApplication {
    name = "homelab-data-ready";
    runtimeInputs = [
      pkgs.util-linux
      config.boot.zfs.package
      pkgs.coreutils
    ];
    text = builtins.readFile ./data-ready.sh;
    # The standalone script is also tested directly with external mount-command fixtures.
    checkPhase = "bash -n $target";
  };
  hddIdleSeconds = "10800"; # Three hours of inactivity.
  rpcPorts = "{ 111, 2049, 4000, 4001, 4002 }";
in
{
  networking.hostId = "68d4a1b2";
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs = {
    extraPools = [ "9917250713661770942" ];
    forceImportRoot = false;
    forceImportAll = false;
    devNodes = "/dev/disk/by-id";
  };
  systemd.services."zfs-import-9917250713661770942" = {
    path = [
      config.boot.zfs.package
      pkgs.gawk
      pkgs.coreutils
    ];
    script = lib.mkForce (builtins.readFile ./import-tank.sh);
    serviceConfig.TimeoutStartSec = "20s";
  };
  fileSystems."/srv/data" = {
    device = "/dev/disk/by-uuid/a7e2ea2a-5d03-4478-9a28-0429ae8ebe2f";
    fsType = "btrfs";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=10s"
    ];
  };
  systemd.services.hd-idle = {
    description = "Spin down Homelab HDDs after inactivity";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = lib.concatStringsSep " " [
        "${lib.getExe pkgs.hd-idle} -i 0 -c ata -s 1"
        "-a /dev/disk/by-id/ata-ST16000NM000J-2TW103_ZR50XLH3 -i ${hddIdleSeconds}"
        "-a /dev/disk/by-id/ata-ST4000VN008-2DR166_ZDHB5295 -i ${hddIdleSeconds}"
        "-a /dev/disk/by-id/ata-ST4000VN008-2DR166_ZDHB52WB -i ${hddIdleSeconds}"
      ];
      Restart = "on-failure";
    };
  };
  users.groups.media.gid = 2000;
  users.users.sebe.extraGroups = [ "media" ];
  environment.systemPackages = [ guard ];
  environment.persistence."/persistent".directories = [
    "/var/lib/nfs"
  ];

  services.nfs.server = {
    enable = true;
    createMountPoints = false;
    exports = "";
    mountdPort = 4002;
    statdPort = 4000;
    lockdPort = 4001;
  };
  services.nfs.settings.nfsd = {
    vers2 = false;
    vers3 = true;
    vers4 = true;
    udp = true;
  };
  systemd.tmpfiles.rules = [
    "d /etc/exports.d 0755 root root -"
    "L /etc/exports.d/homelab.exports - - - - /run/homelab-exports/homelab.exports"
  ];
  systemd.services.homelab-exports = {
    # ponytail: boot-time export snapshot; explicit reload after remount, no hotplug manager.
    description = "Export only verified homelab data filesystems";
    requiredBy = [
      "nfs-server.service"
      "nfs-mountd.service"
    ];
    before = [
      "nfs-server.service"
      "nfs-mountd.service"
    ];
    wants = [
      "srv-data.mount"
      "zfs-mount.service"
    ];
    after = [
      "srv-data.mount"
      "zfs-mount.service"
      "systemd-tmpfiles-setup.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      RuntimeDirectory = "homelab-exports";
      RuntimeDirectoryMode = "0755";
    };
    script = ''
      ${guard}/bin/homelab-data-ready --exports > /run/homelab-exports/homelab.exports.new
      mv /run/homelab-exports/homelab.exports{.new,}
    '';
  };

  networking.nftables.enable = true;
  # Both source and interface matter; never trust all of tailscale0 for RPC.
  networking.firewall.extraInputRules = ''
    iifname "enp2s0" ip saddr 192.168.178.0/24 tcp dport ${rpcPorts} accept
    iifname "enp2s0" ip saddr 192.168.178.0/24 udp dport ${rpcPorts} accept
    iifname "tailscale0" ip saddr 100.64.0.0/10 tcp dport ${rpcPorts} accept
    iifname "tailscale0" ip saddr 100.64.0.0/10 udp dport ${rpcPorts} accept
    iifname "tailscale0" ip6 saddr fd7a:115c:a1e0::/48 tcp dport ${rpcPorts} accept
    iifname "tailscale0" ip6 saddr fd7a:115c:a1e0::/48 udp dport ${rpcPorts} accept
  '';
}
