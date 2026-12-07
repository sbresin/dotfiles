{
  pkgs,
  options,
  inputs,
  ...
}:
{
  # use Lix fork (faster and community driven)
  # use unstable to match Hydra's cached build (stable nixpkgs has different stdenv)
  # ponytail: 2.95 fails to configure in unstable (-Dmimalloc unknown) until
  # NixOS/nixpkgs#573942 reaches nixos-unstable; revert to `latest` after
  nix.package = pkgs.unstable.lixPackageSets.lix_2_96.lix;

  # expose the pinned nixpkgs-unstable input as a registry alias so
  # `nix run/shell nixpkgs-unstable#pkg` resolves to the locked rev in
  # flake.lock (cache-aligned with the system build, reproducible)
  nix.registry.nixpkgs-unstable.flake = inputs.nixpkgs-unstable;

  nix.settings = {
    max-jobs = 4; # max derivations built in parallel
    cores = 4; # threads per derivation
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "sebe" ];

    # the system-level substituters & trusted-public-keys
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
    extra-substituters = [
      "https://nix-community.cachix.org"
    ];
  };

  # builds only get CPU/IO time interactive processes leave unused
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";

  # Use nh nix cli wrapper
  programs.nh.enable = true;

  environment.systemPackages = with pkgs.unstable; [
    git
    nix-output-monitor
  ];

  # run dynamically linked binary
  programs.nix-ld = {
    enable = true;
    libraries =
      options.programs.nix-ld.libraries.default
      ++ (with pkgs; [
        dbus # libdbus-1.so.3
        fontconfig # libfontconfig.so.1
        freetype # libfreetype.so.6
        glib # libglib-2.0.so.0
        libGL # libGL.so.1
        libxkbcommon # libxkbcommon.so.0
        libx11 # libX11.so.6
        vulkan-loader # libvulkan.so.1
        wayland
      ]);
  };
}
