{
  config,
  pkgs,
  lib,
}:
let
  container = config.containers.pi-hole;
  dns = container.config;
  net = dns.systemd.network.networks."40-mv-eth0";
  require = condition: message: lib.assertMsg condition "pi-server DNS: ${message}";
in
assert require (!dns.services.resolved.enable) "resolved must not compete with FTL for port 53";
assert require (
  !dns.services.pihole-ftl.openFirewallDHCP && !dns.services.pihole-ftl.settings.dhcp.active
) "DHCP must stay on FRITZ!Box";
assert require (
  net.networkConfig.Gateway == "192.168.178.1"
  &&
    dns.services.pihole-ftl.settings.dns.upstreams == [
      "1.1.1.1"
      "1.0.0.1"
    ]
  &&
    dns.networking.nameservers == [
      "1.1.1.1"
      "1.0.0.1"
    ]
) "missing direct upstream/default route or a resolver loop";
assert require (
  builtins.elem "192.168.178.3/24" net.address
  && builtins.elem "fd74:f39d:a0b6::3/64" net.address
  && net.linkConfig.MACAddress == "02:00:00:00:00:03"
) "DNS advertisement needs stable IPv4/IPv6 identities";
assert require (
  container.ephemeral
  && container.bindMounts."/var/lib/pihole".hostPath == "/persistent/pi-hole/state"
  && !container.bindMounts."/var/lib/pihole".isReadOnly
  && dns.users.users.pihole.uid == 998
  && dns.users.groups.pihole.gid == 998
) "Pi-hole state/ownership must survive container replacement";
assert require (
  config.sebe.impermanence.enable
  && lib.all (key: lib.hasPrefix "/persistent/etc/ssh/" key.path) config.services.openssh.hostKeys
) "host identity must survive tmpfs reboot";
assert require (
  config.hardware.deviceTree.name == null
  && !config.boot.loader.systemd-boot.installDeviceTree
  && !(config.boot.bootspec.extensions."org.nixos.systemd-boot" ? devicetree)
) "preserve the firmware-patched CM4 tree, overlays and per-device data instead of replacing it";
assert require (
  let
    link = config.systemd.network.links."10-cm4-ethernet" or { };
  in
  (link.matchConfig.Driver or "") == "bcmgenet"
  && (link.linkConfig.Name or "") == "eth0"
  && (link.linkConfig.MACAddress or "") == "d8:3a:dd:b6:a7:8d"
  && (link.linkConfig.MACAddressPolicy or "") == "none"
  && (link.linkConfig.NamePolicy or null) == ""
  && config.networking.macvlans.mv-eth0-host.interface == "eth0"
  && config.systemd.network.networks."45-eth0".matchConfig.Name == "eth0"
  && config.systemd.network.networks."50-mv-eth0-host".networkConfig.BindCarrier == "eth0"
  && container.macvlans == [ "eth0" ]
  && builtins.hasAttr "10-cm4-ethernet.link" config.boot.initrd.systemd.network.units
) "onboard Ethernet must retain its native MAC and eth0 name for host and container macvlans";
assert require (
  config.boot.kernelPackages.kernel == pkgs.linuxPackages.kernel
  && config.boot.loader.systemd-boot.enable
  && !config.boot.loader.efi.canTouchEfiVariables
) "keep existing UEFI boot with the unmodified, cached nixpkgs mainline kernel";
assert require (config.system.stateVersion == "25.05") "do not bump stateVersion on upgrade";
assert require (
  !(builtins.hasAttr "/run/pihole-web-auth.env" container.bindMounts)
  && (dns.systemd.services.pihole-ftl.serviceConfig.EnvironmentFile or [ ]) == [ ]
  && dns.systemd.services.pihole-ftl.preStart == ""
  && dns.services.pihole-ftl.settings.webserver.api.pwhash == ""
) "retain the explicitly chosen passwordless UI without a credential-migration dependency";
assert require (lib.all (a: a.assertion) config.assertions) (
  lib.concatMapStringsSep "; " (a: a.message) (builtins.filter (a: !a.assertion) config.assertions)
);
pkgs.writeText "pi-server-dns-check" "Pi-server DNS, persistence, firmware DT handoff and Ethernet checks passed.\n"
