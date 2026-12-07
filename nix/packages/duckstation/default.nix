{
  lib,
  appimageTools,
  fetchurl,
  ...
}:
let
  pname = "duckstation-qt";
  version = "0.1-12870";
  releaseTag = "v${version}";
  src = fetchurl {
    url = "https://github.com/stenzek/duckstation/releases/download/${releaseTag}/DuckStation-x64.AppImage";
    hash = "sha256-wv0mJXrFz+/k93thsEuP4pn5xODPa4UfxSWcgVl5Rmo=";
  };
  appimageContents = appimageTools.extractType2 {
    inherit pname version src;
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${appimageContents}/usr/share/applications/org.duckstation.DuckStation.desktop \
      $out/share/applications/org.duckstation.DuckStation.desktop

    install -Dm644 ${appimageContents}/usr/share/icons/hicolor/512x512/apps/org.duckstation.DuckStation.png \
      $out/share/icons/hicolor/512x512/apps/org.duckstation.DuckStation.png
    install -Dm644 ${appimageContents}/usr/share/metainfo/org.duckstation.DuckStation.metainfo.xml \
      $out/share/metainfo/org.duckstation.DuckStation.metainfo.xml
  '';

  meta = with lib; {
    description = "Fast PlayStation 1 emulator";
    homepage = "https://github.com/stenzek/duckstation";
    license = licenses.gpl3Only;
    platforms = [ "x86_64-linux" ];
    maintainers = [ ];
  };
}
