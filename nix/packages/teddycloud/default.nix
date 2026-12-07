{
  lib,
  stdenv,
  fetchgit,
  protobufc,
  makeWrapper,
  bash,
  coreutils,
  ffmpeg,
  openssl,
  libfaketime,
  python3,
  runCommand,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "teddycloud";
  version = "0.7.1";
  src = fetchgit {
    url = "https://github.com/toniebox-reverse-engineering/teddycloud.git";
    rev = "907acea50ad00ae22b4ef2c690f5b8e564f8a474";
    hash = "sha256-4eUqo2LOMkm/KcBj7vGLiyKXssyKluVA2BIit80yPho=";
    fetchSubmodules = true;
  };
  nativeBuildInputs = [
    protobufc
    makeWrapper
  ];
  enableParallelBuilding = true;
  makeFlags = [
    "NO_SANITIZERS=1"
    "NO_WARN_FAIL=1"
    "GIT_DIRTY=0"
    "GIT_SHA=907acea50ad00ae22b4ef2c690f5b8e564f8a474"
    "GIT_SHORT_SHA=907acea"
    "GIT_TAG=tc_v0.7.1"
    "GIT_BUILD_TIME=1970-01-01"
    "WEB_GIT_DIRTY=0"
    "build_rawDateTime=\"1970-01-01\""
    "build_os_id=\"nixos\""
  ];
  # Avoid upstream's all target: it runs git submodule update and online npm.
  buildPhase = ''
    runHook preBuild
    make -j"$NIX_BUILD_CORES" "''${makeFlagsArray[@]}" $makeFlags build
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/teddycloud $out/bin/teddycloud
    mkdir -p $out/share/teddycloud
    cp -r contrib/. $out/share/teddycloud/
    # The pinned source already includes built web assets; no npm or binary release needed.
    patchShebangs $out/share/teddycloud
    wrapProgram $out/bin/teddycloud --prefix PATH : ${
      lib.makeBinPath [
        bash
        coreutils
        ffmpeg
        openssl
        libfaketime
      ]
    }
    cat > $out/bin/teddycloud-init <<'INIT'
    #!${bash}/bin/bash
    set -euo pipefail
    test "$#" = 1
    state="$1"
    mkdir -p "$state"/{config,certs/server,certs/server_tb2,certs/client,data/content,data/library,data/cache,data/firmware,data/www/custom_img,data/www/plugins,tmp}
    cp -rn --no-preserve=mode,ownership @defaults@/. "$state/"
    INIT
    substituteInPlace $out/bin/teddycloud-init --replace-fail '@defaults@' "$out/share/teddycloud"
    chmod +x $out/bin/teddycloud-init
    wrapProgram $out/bin/teddycloud-init --prefix PATH : ${lib.makeBinPath [ coreutils ]}
    runHook postInstall
  '';
  passthru.tests.smoke = runCommand "teddycloud-smoke" { nativeBuildInputs = [ python3 ]; } ''
    python3 ${./smoke.py} ${finalAttrs.finalPackage}
    touch $out
  '';
  meta = {
    description = "Native TeddyCloud server for Toniebox devices";
    homepage = "https://github.com/toniebox-reverse-engineering/teddycloud";
    license = lib.licenses.gpl2Plus;
    platforms = lib.platforms.linux;
    mainProgram = "teddycloud";
  };
})
