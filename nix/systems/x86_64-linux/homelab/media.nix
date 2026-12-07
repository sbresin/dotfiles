{
  config,
  lib,
  pkgs,
  ...
}:
let
  ready = "/run/current-system/sw/bin/homelab-data-ready";
  network = pkgs.writeText "jellyfin-network.xml" ''
    <?xml version="1.0" encoding="utf-8"?>
    <NetworkConfiguration>
      <EnableIPv4>true</EnableIPv4>
      <EnableIPv6>false</EnableIPv6>
      <InternalHttpPort>8096</InternalHttpPort>
      <EnableHttps>false</EnableHttps>
      <LocalNetworkAddresses><string>127.0.0.1</string></LocalNetworkAddresses>
      <KnownProxies><string>127.0.0.1</string></KnownProxies>
    </NetworkConfiguration>
  '';
in
{
  services.jellyfin = {
    enable = true;
    openFirewall = false;
  };
  services.navidrome = {
    enable = true;
    openFirewall = false;
    settings = {
      Address = "127.0.0.1";
      Port = 4533;
      MusicFolder = "/srv/ssd-storage/music";
    };
  };
  users.users.jellyfin.extraGroups = [ "media" ];
  users.users.navidrome.extraGroups = [ "media" ];
  environment.persistence."/persistent".directories = [
    {
      directory = "/var/lib/jellyfin";
      user = "jellyfin";
      group = "jellyfin";
      mode = "0700";
    }
    {
      directory = "/var/cache/jellyfin";
      user = "jellyfin";
      group = "jellyfin";
      mode = "0700";
    }
    {
      directory = "/var/lib/navidrome";
      user = "navidrome";
      group = "navidrome";
      mode = "0700";
    }
  ];
  systemd.tmpfiles.settings.navidromeDirs."/srv/ssd-storage/music"."d" = {
    mode = lib.mkForce "2770";
    user = lib.mkForce "sebe";
    group = lib.mkForce "media";
  };
  systemd.services.homelab-media-directory = {
    wants = [ "srv-data.mount" ];
    after = [ "srv-data.mount" ];
    before = [ "jellyfin.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecCondition = "${ready} /srv/data";
      ExecStart = "${ready} --prepare-media";
    };
  };
  systemd.services.jellyfin = {
    requires = [ "homelab-media-directory.service" ];
    after = [ "homelab-media-directory.service" ];
    serviceConfig = {
      ExecCondition = "${ready} /srv/data";
      InaccessiblePaths = [
        "-/tank"
        "-/srv/data/recovery"
      ];
      ReadOnlyPaths = [ "/srv/data/media" ];
    };
    # Network settings are declarative; application accounts/libraries remain persistent.
    preStart = ''
      mkdir -p ${config.services.jellyfin.configDir}
      cp ${network} ${config.services.jellyfin.configDir}/network.xml
      chmod 0600 ${config.services.jellyfin.configDir}/network.xml
    '';
  };
  systemd.services.navidrome.unitConfig.ConditionPathIsMountPoint = "/srv/ssd-storage";
}
