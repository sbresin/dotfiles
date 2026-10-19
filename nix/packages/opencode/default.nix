{ pkgs, lib, ... }:
let
  version = "1.18.33";
  srcHash = "sha256-x1ZG4/zsL1/EfpelNByRMi5mSHumXfmoq/LPQ3+jhrc=";
  nodeModulesHash = "sha256-3QJzASZSJfWqbFpbxzIQ/ZRRaFX8KAF4Jd2BI6v9e+s=";

  # Get base package and build a new node_modules with our src/hash
  base = pkgs.unstable.opencode;

  src = pkgs.fetchFromGitHub {
    owner = "anomalyco";
    repo = "opencode";
    tag = "v${version}";
    hash = srcHash;
  };

  # Upstream moved node_modules to passthru; override it with our version's hash
  customNodeModules = base.passthru.node_modules.overrideAttrs {
    inherit version src;
    outputHash = nodeModulesHash;
  };
in
base.overrideAttrs (
  _final: old: {
    inherit version src;

    # Use our custom node_modules in configurePhase
    configurePhase = ''
      runHook preConfigure
      cp -R ${customNodeModules}/. .
      patchShebangs node_modules
      patchShebangs packages/*/node_modules
      runHook postConfigure
    '';

    passthru = old.passthru // {
      node_modules = customNodeModules;
    };

    # Add makeBinaryWrapper to build inputs (replaces makeWrapper from upstream)
    nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.makeBinaryWrapper ];

    # Override installPhase to use makeBinaryWrapper instead of wrapProgram.
    # This preserves argv0, allowing our ~/.local/bin/opencode wrapper to set
    # a custom process name (e.g., "opencode /path/to/project") via exec -a,
    # which propagates through to the final binary and shows up in btop/htop.
    #
    # The upstream wrapProgram creates a shell script that resets $0 to the
    # script path, losing any custom argv0. makeBinaryWrapper with
    # --inherit-argv0 preserves it.
    #
    # We also skip the legacy DB migration (--run block) since we don't need it.
    installPhase = ''
      runHook preInstall

      install -Dm755 dist/opencode-*/bin/opencode $out/bin/.opencode-unwrapped
      makeBinaryWrapper $out/bin/.opencode-unwrapped $out/bin/opencode \
        --inherit-argv0 \
        --prefix PATH : ${lib.makeBinPath [ pkgs.ripgrep ]} \
        --prefix LD_LIBRARY_PATH : ${pkgs.unstable.stdenv.cc.cc.lib}/lib \
        --set OPENCODE_DISABLE_AUTOUPDATE true

      install -Dm644 ${pkgs.models-dev}/dist/_api.json $out/share/model-schema.json
      install -Dm644 config.json $out/share/config.json
      install -Dm644 tui.json $out/share/tui.json
      install -Dm644 ../web/public/theme.json $out/share/theme.json

      runHook postInstall
    '';

    # Clear postFixup since we handle wrapping in installPhase now
    postFixup = "";
  }
)
