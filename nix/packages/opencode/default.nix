{ pkgs, ... }:
let
  version = "1.18.27";
  srcHash = "sha256-whpu6YnWe82VXYzHib22OZx/TAlzSWi2D7HAW+1GMII=";
  nodeModulesHash = "sha256-13g7po/CIYYN5MoWF2RI5qSREk137szpNxNiVNTFdY8=";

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

    # The embedded native file watcher addon (.node) needs libstdc++ at
    # runtime via dlopen, but upstream packaging only sets PATH in the
    # wrapper. Composes with upstream's wrapper (wrapProgram appends "_"
    # to the hidden path if already wrapped).
    postFixup = ''
      wrapProgram $out/bin/opencode \
        --prefix LD_LIBRARY_PATH : ${pkgs.unstable.stdenv.cc.cc.lib}/lib
    '';
  }
)
