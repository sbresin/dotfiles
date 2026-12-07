{ pkgs, ... }:
let
  state = "/persistent/var/lib/teddycloud";
in
{
  users.groups.teddycloud.gid = 990;
  users.users.teddycloud = {
    isSystemUser = true;
    uid = 990;
    group = "teddycloud";
  };
  systemd.tmpfiles.rules = [
    "d ${state} 0700 teddycloud teddycloud -"
    "d ${state}/tmp 0700 teddycloud teddycloud -"
  ];
  systemd.network.networks."30-tc-web" = {
    matchConfig.Name = "tc-web";
    linkConfig.RequiredForOnline = "no";
    networkConfig = {
      KeepConfiguration = "yes";
      LinkLocalAddressing = "no";
      IPv6AcceptRA = false;
    };
  };
  containers.teddycloud = {
    autoStart = true;
    ephemeral = true;
    privateNetwork = true;
    macvlans = [ "enp2s0" ];
    extraVeths.tc-web = {
      hostAddress = "10.233.11.1/32";
      localAddress = "10.233.11.2/32";
    };
    bindMounts = {
      "/var/lib/teddycloud" = {
        hostPath = state;
        isReadOnly = false;
      };
      "/tmp" = {
        hostPath = "${state}/tmp";
        isReadOnly = false;
      };
    };
    config = {
      nixpkgs.pkgs = pkgs;
      system.stateVersion = "26.05";
      networking = {
        hostName = "teddycloud";
        useDHCP = false;
        useNetworkd = true;
        useHostResolvConf = false;
        # Bypass box-specific LAN cloud-name overrides, avoiding a self-loop.
        nameservers = [
          "1.1.1.1"
          "1.0.0.1"
        ];
        nftables.enable = true;
        # Keep native 443 working if the box cannot use the altPort patch.
        nftables.tables.teddy-device-port = {
          family = "ip";
          content = ''
            chain prerouting {
              type nat hook prerouting priority dstnat; policy accept;
              iifname "mv-enp2s0" ip daddr 192.168.178.11 tcp dport 10443 redirect to :443
            }
          '';
        };
        firewall = {
          enable = true;
          extraInputRules = ''
            iifname "tc-web" ip saddr 10.233.11.1 tcp dport 80 accept
            iifname "mv-enp2s0" ip saddr 192.168.178.0/24 tcp dport 443 accept
            iifname "mv-enp2s0" ip daddr 192.168.178.11 tcp dport 443 ct status dnat ct original proto-dst 10443 accept
          '';
        };
      };
      systemd.network.networks = {
        "20-device-lan" = {
          matchConfig.Name = "mv-enp2s0";
          linkConfig.MACAddress = "02:00:00:00:00:11";
          address = [ "192.168.178.11/24" ];
          networkConfig = {
            Gateway = "192.168.178.1";
            IPv6AcceptRA = false;
            LinkLocalAddressing = "no";
          };
        };
        "30-tc-web" = {
          matchConfig.Name = "tc-web";
          linkConfig.RequiredForOnline = "no";
          networkConfig = {
            KeepConfiguration = "yes";
            LinkLocalAddressing = "no";
            IPv6AcceptRA = false;
          };
        };
      };
      users.groups.teddycloud.gid = 990;
      users.users.teddycloud = {
        isSystemUser = true;
        uid = 990;
        group = "teddycloud";
      };
      systemd.services.teddycloud = {
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        environment.TMPDIR = "/var/lib/teddycloud/tmp";
        preStart = "${pkgs.sebe.teddycloud}/bin/teddycloud-init /var/lib/teddycloud";
        serviceConfig = {
          User = "teddycloud";
          Group = "teddycloud";
          WorkingDirectory = "/var/lib/teddycloud";
          ExecStart = "${pkgs.sebe.teddycloud}/bin/teddycloud --base_path /var/lib/teddycloud --config-set frontend.web_auth_enabled=true";
          Restart = "on-failure";
          UMask = "0077";
          AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
          CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ReadWritePaths = [
            "/var/lib/teddycloud"
            "/tmp"
          ];
        };
      };
    };
  };
}
