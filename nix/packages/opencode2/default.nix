{ pkgs, ... }:
let
  version = "2.4.5";
  srcHash = "sha256-PnQXm5mhKi014TBzIMDoiueihZO8Sk7FoP2S3Vlqk44=";
  nodeModulesHash = "sha256-mdDpx06d+ua9sjCe5WP1Y+e2CiO0ucWsORkNVeZ/+3g=";

  src = pkgs.fetchFromGitHub {
    owner = "anomalyco";
    repo = "opencode";
    tag = "v${version}";
    hash = srcHash;
  };

  node_modules = pkgs.callPackage ./node-modules.nix {
    inherit src version;
    hash = nodeModulesHash;
  };
in
pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "opencode2";
  inherit version src;
  inherit node_modules;

  nativeBuildInputs = [
    pkgs.bun
    pkgs.nodejs
    pkgs.installShellFiles
    pkgs.makeBinaryWrapper
    pkgs.models-dev
    pkgs.writableTmpDirAsHomeHook
  ];

  # Upstream's nix/opencode.nix does the same: nixpkgs bun often lags packageManager.
  postPatch = ''
    substituteInPlace packages/script/src/index.ts \
      --replace-fail 'throw new Error(`This script requires bun@''${expectedBunVersionRange}' \
                     'console.warn(`Warning: This script requires bun@''${expectedBunVersionRange}'
  '';

  configurePhase = ''
    runHook preConfigure

    cp -R ${finalAttrs.node_modules}/. .
    patchShebangs node_modules
    patchShebangs packages/*/node_modules

    runHook postConfigure
  '';

  env = {
    MODELS_DEV_API_JSON = "${pkgs.models-dev}/dist/_api.json";
    OPENCODE_DISABLE_MODELS_FETCH = true;
    OPENCODE_VERSION = version;
    OPENCODE_CHANNEL = "prod";
    NODE_OPTIONS = "--max-old-space-size=4096";
  };

  buildPhase = ''
    runHook preBuild

    cd packages/cli
    bun --bun ./script/build.ts --single --skip-install

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install -Dm755 dist/cli-*/bin/opencode $out/bin/opencode
    wrapProgram $out/bin/opencode \
      --prefix PATH : ${
        pkgs.lib.makeBinPath [ pkgs.ripgrep ]
      } ${pkgs.lib.optionalString pkgs.stdenvNoCC.hostPlatform.isLinux ''
        --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath [ pkgs.wayland ]}
      ''}

    runHook postInstall
  '';

  postInstall = pkgs.lib.optionalString (pkgs.stdenvNoCC.buildPlatform.canExecute pkgs.stdenvNoCC.hostPlatform) ''
    installShellCompletion --cmd opencode \
      --bash <($out/bin/opencode --completions bash) \
      --zsh <($out/bin/opencode --completions zsh) \
      --fish <($out/bin/opencode --completions fish)
  '';

  nativeInstallCheckInputs = [
    pkgs.versionCheckHook
    pkgs.writableTmpDirAsHomeHook
  ];
  doInstallCheck = true;
  versionCheckKeepEnvironment = [
    "HOME"
    "OPENCODE_DISABLE_MODELS_FETCH"
  ];
  versionCheckProgramArg = "--version";

  passthru = {
    inherit node_modules;
  };

  meta = {
    description = "The open source coding agent, V2";
    homepage = "https://opencode.ai";
    license = pkgs.lib.licenses.mit;
    mainProgram = "opencode";
    platforms = [
      "aarch64-linux"
      "x86_64-linux"
    ];
  };
})
