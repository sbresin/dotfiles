# Prebuilt static Go binary from GitHub releases. Avoids nixpkgs' fastly,
# which wraps a from-source viceroy that breaks on rustc bumps.
# `fastly compute serve` downloads its own viceroy (dynamic, runs via nix-ld).
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  arch = if stdenvNoCC.hostPlatform.isAarch64 then "arm64" else "amd64";
  hashes = {
    amd64 = "sha256-CHmsidi/pzq1N+b50L+/WDgroMLEXLUamjyJjcE2x8Q=";
    arm64 = "sha256-3HNQtU1kL6dYBBcZFIY+6cCSwGbouZ8rvPBuShwmJKo=";
  };
in
stdenvNoCC.mkDerivation rec {
  pname = "fastly-bin";
  version = "17.2.0";

  src = fetchurl {
    url = "https://github.com/fastly/cli/releases/download/v${version}/fastly_v${version}_linux-${arch}.tar.gz";
    hash = hashes.${arch};
  };

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm755 fastly $out/bin/fastly
    runHook postInstall
  '';

  meta = {
    description = "Fastly CLI (prebuilt binary)";
    homepage = "https://github.com/fastly/cli";
    license = lib.licenses.asl20;
    mainProgram = "fastly";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
