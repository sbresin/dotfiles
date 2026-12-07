{
  lib,
  appimageTools,
  fetchurl,
  gnused,
  enableNvidiaOffload ? false,
  ...
}:
let
  pname = "dusklight";
  version = "2.0.1";
  releaseTag = "v${version}";
  src = fetchurl {
    url = "https://github.com/TwilitRealm/dusklight/releases/download/${releaseTag}/Dusklight-${releaseTag}-linux-x86_64.AppImage";
    hash = "sha256:bd6b016c212033c424431b087ad1b96ba7d223102188aa2994cb0d9cc657a879";
  };
  appimageContents = appimageTools.extractType2 {
    inherit pname version src;
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${appimageContents}/dev.twilitrealm.dusk.desktop \
      $out/share/applications/dev.twilitrealm.dusk.desktop

    ${lib.optionalString enableNvidiaOffload ''
      ${gnused}/bin/sed -i 's#^Exec=#Exec=nvidia-offload #g' \
        $out/share/applications/dev.twilitrealm.dusk.desktop
    ''}

    for size in 16x16 32x32 48x48 64x64 128x128 256x256 512x512 1024x1024; do
      install -Dm644 ${appimageContents}/usr/share/icons/hicolor/$size/apps/dev.twilitrealm.dusk.png \
        $out/share/icons/hicolor/$size/apps/dev.twilitrealm.dusk.png
    done
  '';

  meta = with lib; {
    description = "An emulator for The Legend of Zelda: Twilight Princess";
    homepage = "https://github.com/TwilitRealm/dusklight";
    license = licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
    maintainers = [ ];
  };
}
