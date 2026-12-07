{
  description = "sebe nix config";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    hex = {
      url = "github:anomalyco/hex/v3.5.2";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
    };

    # use home-manager
    home-manager = {
      url = "github:nix-community/home-manager?ref=release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # manages bind mounts to persistent storage
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # secureboot for nixOS
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # declarative disk partitioning
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # declarative flatpak installs
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";

    # Qt6 theme engine for Hyprland (replaces qt6ct)
    hyprqt6engine = {
      url = "github:hyprwm/hyprqt6engine";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    peek-a-meet = {
      url = "git+https://github.com/sbresin/peek-a-meet.git";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # screenshot utility for Hyprland (replaces hyprshot)
    hyprcap.url = "github:alonso-herreros/hyprcap";
  };

  outputs =
    {
      self,
      nixpkgs,
      ...
    }@inputs:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;

      # Shared unfree package allowlist
      allowedUnfreePackages = [
        "corefonts"
        "nvidia-x11"
        "nvidia-settings"
        "dank-mono"
        "dank-mono-nerd"
        "terraform"
        "ngrok"
        "steam"
        "steam-unwrapped"
        "zsh-abbr"
        "rpcs3"
        "1password"
        "1password-cli"
        "1password-gui"
        "castlabs-electron"
        "claude-code"
        "xrt-plugin-amdxdna"
        "fastflowlm"
        "rtk"
      ];

      # Shared nixpkgs config (allowUnfree + ROCm for Linux)
      mkNixpkgsConfig =
        {
          system ? "x86_64-linux",
          extraConfig ? { },
        }:
        {
          allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) allowedUnfreePackages;
        }
        // nixpkgs.lib.optionalAttrs (nixpkgs.lib.hasSuffix "-linux" system) {
          rocmSupport = true;
        }
        // extraConfig;

      # Auto-import all NixOS modules from nix/modules/nixos/*/
      nixosModulesList =
        let
          dir = ./nix/modules/nixos;
        in
        map (name: dir + "/${name}") (builtins.attrNames (builtins.readDir dir));

      # Auto-import all home-manager modules from nix/modules/home/*/
      homeModulesList =
        let
          dir = ./nix/modules/home;
        in
        map (name: dir + "/${name}") (builtins.attrNames (builtins.readDir dir));

      # Pre-compute unstable pkgs per system — outside overlay fixed-point.
      # This avoids the expensive `import nixpkgs-unstable` inside the overlay,
      # where it would depend on `prev.config` and get entangled with the
      # fixed-point resolution. Benchmarked at 35% faster eval (77s → 50s).
      # Temporary overrides for upstream-broken packages in nixpkgs-unstable.
      # Plain binding (not self.overlays.*) so it does not re-enter the
      # unstablePkgs fixed-point below.
      unstableFixesOverlay = import ./nix/overlays/unstable-fixes;

      unstablePkgs = builtins.listToAttrs (
        map (system: {
          name = system;
          value = import inputs.nixpkgs-unstable {
            inherit system;
            config = mkNixpkgsConfig { inherit system; };
            overlays = [ unstableFixesOverlay ];
          };
        }) systems
      );

      sharedOverlays = with self.overlays; [
        unstable
        lix
        sebe-packages
      ];

      # Shared NixOS modules applied to ALL hosts
      sharedNixosModules = [
        inputs.home-manager.nixosModules.home-manager
        inputs.impermanence.nixosModules.impermanence
        inputs.lanzaboote.nixosModules.lanzaboote
        inputs.nix-flatpak.nixosModules.nix-flatpak

        # nixpkgs config + home-manager settings (overlays set per-host in mkNixos)
        {
          nixpkgs.config = mkNixpkgsConfig { };

          home-manager = {
            useUserPackages = true;
            useGlobalPkgs = true;
            backupFileExtension = "backuphm";
            extraSpecialArgs = { inherit inputs self; };
            sharedModules = homeModulesList;
          };
        }
      ]
      ++ nixosModulesList;

      # Helper to create a NixOS system configuration
      mkNixos =
        {
          hostPath,
          system ? "x86_64-linux",
          extraModules ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          specialArgs = { inherit inputs self; };
          modules =
            sharedNixosModules ++ [ { nixpkgs.overlays = sharedOverlays; } ] ++ extraModules ++ [ hostPath ];
        };

      # Helper to create a standalone home-manager configuration
      mkHome =
        {
          system,
          homePath,
        }:
        inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs {
            inherit system;
            overlays = sharedOverlays;
            config = mkNixpkgsConfig { inherit system; };
          };
          extraSpecialArgs = { inherit inputs self; };
          modules = homeModulesList ++ [ homePath ];
        };
    in
    {
      overlays = {
        unstable = import ./nix/overlays/unstable { inherit inputs unstablePkgs; };
        unstable-fixes = unstableFixesOverlay;
        lix = import ./nix/overlays/lix;
        sebe-packages = import ./nix/overlays/sebe-packages { inherit inputs; };
      };

      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = sharedOverlays;
            config.allowUnfree = true;
          };
        in
        pkgs.sebe
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      checks.x86_64-linux.homelab-config = import ./nix/systems/x86_64-linux/homelab/checks.nix {
        inherit (nixpkgs) lib;
        inherit (self.nixosConfigurations.homelab) pkgs config;
      };

      checks.aarch64-linux.pi-server-dns = import ./nix/systems/aarch64-linux/pi-server/checks.nix {
        inherit (nixpkgs) lib;
        inherit (self.nixosConfigurations.pi-server) pkgs config;
      };

      checks.x86_64-linux.homelab-dns =
        let
          cfg = self.nixosConfigurations.pi-server.config.containers.pi-hole.config;
        in
        assert
          cfg.services.pihole-ftl.settings.dns.hosts == [
            "192.168.178.10 jelly.home.sbresin.de"
            "192.168.178.10 navi.home.sbresin.de"
            "192.168.178.10 teddy.home.sbresin.de"
            "192.168.178.11 t.sbresin.de"
          ];
        assert !cfg.services.pihole-ftl.openFirewallDHCP;
        assert builtins.elem "192.168.178.3/24" cfg.systemd.network.networks."40-mv-eth0".address;
        self.nixosConfigurations.homelab.pkgs.writeText "homelab-dns-check" "Pi-hole homelab records verified.\n";

      nixosConfigurations = {
        usb-installer = nixpkgs.lib.nixosSystem {
          modules = [
            ({ modulesPath, ... }: {
              imports = [
                (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
              ];
              nixpkgs.hostPlatform = "x86_64-linux";
              networking.hostName = "nixos-usb";
              users.users.root.openssh.authorizedKeys.keys = [
                "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIARDUSJe+7l/6PKYcXQyFyoMYeZE7s/zGIbtoXmZfB7y sebe@blade15"
              ];
              services.openssh.settings.PasswordAuthentication = false;
              isoImage.squashfsCompression = "zstd";
            })
          ];
        };

        homelab = mkNixos {
          hostPath = ./nix/systems/x86_64-linux/homelab;
          extraModules = [ inputs.disko.nixosModules.default ];
        };

        homelab-bootstrap = self.nixosConfigurations.homelab.extendModules {
          modules = [
            ({ lib, ... }: {
              boot.lanzaboote.measuredBoot.enable = lib.mkForce false;
              boot.lanzaboote.pkiBundle = lib.mkForce "/persistent/var/lib/sbctl";
            })
          ];
        };

        blade15 = mkNixos {
          hostPath = ./nix/systems/x86_64-linux/blade15;
          extraModules = [
            { home-manager.users.sebe = import (./nix/homes/x86_64-linux + "/sebe@blade15"); }
          ];
        };

        MONDO-1504 = mkNixos {
          hostPath = ./nix/systems/x86_64-linux/MONDO-1504;
          extraModules = [
            inputs.disko.nixosModules.default
            { home-manager.users.sebe = import (./nix/homes/x86_64-linux + "/sebe@MONDO-1504"); }
          ];
        };

        pi-server = mkNixos {
          hostPath = ./nix/systems/aarch64-linux/pi-server;
          system = "aarch64-linux";
          extraModules = [ inputs.disko.nixosModules.default ];
        };
      };

      homeConfigurations = {
        "sebe@blade15" = mkHome {
          system = "x86_64-linux";
          homePath = ./nix/homes/x86_64-linux + "/sebe@blade15";
        };

        "sebe@MONDO-1504" = mkHome {
          system = "x86_64-linux";
          homePath = ./nix/homes/x86_64-linux + "/sebe@MONDO-1504";
        };
      };
    };
}
