{ pkgs, ... }:
{
  boot.kernelPackages = pkgs.linuxPackages;
  boot.initrd.availableKernelModules = [
    "ahci"
    "xhci_pci"
    "usb_storage"
    "usbhid"
    "sd_mod"
    "nvme"
  ];
  boot.kernelModules = [ "kvm-intel" ];
  hardware.cpu.intel.updateMicrocode = true;
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 4;
  };
  boot.loader.efi.canTouchEfiVariables = true;
  networking = {
    useDHCP = false;
    useNetworkd = true;
    firewall.enable = true;
  };
  systemd.network.networks."20-lan" = {
    matchConfig = {
      Name = "enp2s0";
      PermanentMACAddress = "fc:34:97:c0:6b:c9";
    };
    networkConfig.DHCP = "yes";
    dhcpV4Config.ClientIdentifier = "mac";
  };
}
