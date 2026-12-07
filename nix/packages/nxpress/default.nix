{
  lib,
  buildGo127Module,
  fetchFromGitHub,
  pkg-config,
  wrapGAppsHook3,
  gtk3,
  webkitgtk_4_1,
  nodejs,
  desktop-file-utils,
}:
buildGo127Module rec {
  pname = "nxpress";
  version = "1.7.37";

  src = fetchFromGitHub {
    owner = "DeLFuS77";
    repo = "NXPress";
    tag = version;
    hash = "sha256-p41YDsDXDJX2wrTr8HVtOecCo8zC8LThwCwsQDpIaNM=";
  };

  vendorHash = "sha256-ujOLqtGAn3ETZiLRZjiXgdwdi4fcAKXB0IryezMJR/Y=";
  subPackages = [ "." ];
  tags = [
    "desktop"
    "production"
    "webkit2_41"
  ];
  # A non-release version skips upstream release checks for this Nix-managed build.
  ldflags = [
    "-s"
    "-w"
    "-X main.version=${version}-nix"
  ];

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook3
  ];
  buildInputs = [
    gtk3
    webkitgtk_4_1
  ];
  nativeCheckInputs = [ nodejs ];
  nativeInstallCheckInputs = [ desktop-file-utils ];

  checkPhase = ''
    runHook preCheck
    go test -tags desktop,production,webkit2_41 ./...
    runHook postCheck
  '';

  postInstall = ''
    mv "$out/bin/NXPress" "$out/bin/nxpress"
    install -Dm644 build/linux/nxpress.desktop "$out/share/applications/nxpress.desktop"
    # Upstream reserves its branded icon for official releases (TRADEMARKS.md).
    install -Dm644 build/unofficial.png "$out/share/pixmaps/nxpress.png"
    substituteInPlace "$out/share/applications/nxpress.desktop" \
      --replace-fail "Name=NXPress" "Name=NXPress (unofficial build)" \
      --replace-fail "Exec=nxpress %F" "Exec=$out/bin/nxpress %F"
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    "$out/bin/nxpress" --version
    "$out/bin/nxpress" --help > /dev/null
    desktop-file-validate "$out/share/applications/nxpress.desktop"
    test -s "$out/share/pixmaps/nxpress.png"
    runHook postInstallCheck
  '';

  meta = with lib; {
    description = "Compress and decompress Nintendo Switch NSP and XCI files to NSZ and XCZ";
    homepage = "https://github.com/DeLFuS77/NXPress";
    license = licenses.agpl3Only;
    platforms = platforms.linux;
    mainProgram = "nxpress";
  };
}
