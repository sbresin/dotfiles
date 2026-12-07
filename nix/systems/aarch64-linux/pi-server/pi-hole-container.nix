{
  pkgs,
  ...
}:
let
  upstreams = [
    "1.1.1.1"
    "1.0.0.1"
  ];
in
{
  # Parent remains root-only even after container tmpfiles assigns state to UID 998.
  systemd.tmpfiles.rules = [
    "d /persistent/pi-hole 0700 root root -"
    "d /persistent/pi-hole/state 0700 998 998 -"
  ];
  containers.pi-hole = {
    autoStart = true;
    ephemeral = true;
    macvlans = [ "eth0" ];
    privateNetwork = true;
    bindMounts."/var/lib/pihole" = {
      hostPath = "/persistent/pi-hole/state";
      isReadOnly = false;
    };
    #extraFlags = ["-U"]; # private user namespace
    config =
      { ... }:
      {
        nixpkgs.pkgs = pkgs; # use host packages
        networking = {
          hostName = "pi-hole";
          useDHCP = false;
          useNetworkd = true;
          useHostResolvConf = false;
          nameservers = upstreams;
          firewall.enable = true;
        };
        # FTL owns port 53; the container needs no competing stub resolver.
        services.resolved.enable = false;
        users.users.pihole.uid = 998;
        users.groups.pihole.gid = 998;
        systemd.network = {
          enable = true;
          networks = {
            "40-mv-eth0" = {
              matchConfig.Name = "mv-eth0";
              linkConfig.MACAddress = "02:00:00:00:00:03";
              linkConfig.RequiredForOnline = "routable";
              address = [
                "192.168.178.3/24"
                # Prefix observed on the existing FRITZ!Box LAN; DAD must pass.
                "fd74:f39d:a0b6::3/64"
              ];
              networkConfig = {
                DHCP = "no";
                Gateway = "192.168.178.1";
                IPv6AcceptRA = true;
                IPv6PrivacyExtensions = false;
              };
              # dhcpV4Config.ClientIdentifier = "mac";
            };
          };
        };

        # These modules are now native to the pinned stable NixOS release.
        services.pihole-ftl = {
          enable = true;
          openFirewallWebserver = true;
          openFirewallDNS = true;
          openFirewallDHCP = false;
          settings = {
            # Explicit operator choice: retain today's passwordless administration.
            webserver.api.pwhash = "";
            dhcp.active = false;
            dns = {
              inherit upstreams;
              listeningMode = "LOCAL";
            };
          };
          # Live inventory supplied by the operator on 2026-11-23 was [].
          settings.dns.hosts = [
            "192.168.178.10 jelly.home.sbresin.de"
            "192.168.178.10 navi.home.sbresin.de"
            "192.168.178.10 teddy.home.sbresin.de"
            "192.168.178.11 t.sbresin.de"
          ];
        };

        services.pihole-web = {
          enable = true;
          ports = [
            "80r"
            "443s"
          ];
        };

        system.stateVersion = "25.05";
      };
  };
}
