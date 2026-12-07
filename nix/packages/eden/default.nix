{
  lib,
  appimageTools,
  dwarfs,
  fetchurl,
  runCommand,
  ...
}:
let
  pname = "eden";
  version = "1796600790.a792d808f4";
  revision = lib.last (lib.splitString "." version);
  src = fetchurl {
    url = "https://nightly.eden-emu.dev/v${version}/Eden-Linux-${revision}-amd64-clang-pgo.AppImage";
    hash = "sha256-A9cD5ZOdYQd3vWzxIBeffJg3SZkDPLrezC+pu8UCkq8=";
  };
  # Upstream uses DwarFS rather than the SquashFS expected by extractType2.
  appimageContents =
    runCommand "${pname}-${version}-extracted"
      {
        nativeBuildInputs = [ dwarfs ];
      }
      ''
        mkdir -p $out
        dwarfsextract -i ${src} -o $out
      '';
in
appimageTools.wrapAppImage {
  inherit pname version;
  src = appimageContents;
  passthru = { inherit src; };

  extraInstallCommands = ''
    install -Dm644 ${appimageContents}/dev.eden_emu.eden.desktop \
      $out/share/applications/dev.eden_emu.eden.desktop
    install -Dm644 ${appimageContents}/dev.eden_emu.eden.svg \
      $out/share/icons/hicolor/scalable/apps/dev.eden_emu.eden.svg
  '';

  meta = with lib; {
    description = "Switch 1 emulator derived from Yuzu and Sudachi (nightly, Clang PGO)";
    homepage = "https://git.eden-emu.dev/eden-ci/nightly/releases";
    license = licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "eden";
  };
}
