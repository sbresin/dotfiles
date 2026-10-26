{
  pkgs,
  src,
  version,
  hash,
}:
let
  platform = pkgs.stdenvNoCC.hostPlatform;
  bunCpu = if platform.isAarch64 then "arm64" else "x64";
  bunOs = "linux";
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "opencode2-node_modules";
  inherit version src;

  impureEnvVars = pkgs.lib.fetchers.proxyImpureEnvVars ++ [
    "GIT_PROXY_COMMAND"
    "SOCKS_SERVER"
  ];

  nativeBuildInputs = [ pkgs.bun ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild

    export BUN_INSTALL_CACHE_DIR=$(mktemp -d)
    # Include root dependencies so Bun resolves the same peer contexts as a normal install
    # (otherwise @opentui/core gets duplicated and the TUI crashes; anomalyco/opencode#56856).
    bun install \
      --cpu="${bunCpu}" \
      --os="${bunOs}" \
      --filter './' \
      --filter './packages/cli' \
      --filter './packages/desktop' \
      --filter './packages/app' \
      --frozen-lockfile \
      --ignore-scripts \
      --no-progress
    bun --bun nix/scripts/canonicalize-node-modules.ts
    bun --bun nix/scripts/normalize-bun-binaries.ts

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out
    find . -type d -name node_modules -exec cp -R --parents {} $out \;

    runHook postInstall
  '';

  dontFixup = true;

  outputHashAlgo = "sha256";
  outputHashMode = "recursive";
  outputHash = hash;
}
