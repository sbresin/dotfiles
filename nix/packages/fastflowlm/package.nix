{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  cmake,
  ninja,
  git,
  pkg-config,
  boost,
  curl,
  ffmpeg,
  fftw,
  fftwFloat,
  fftwLongDouble,
  libdrm,
  libuuid,
  libedit,
  cargo,
  rustc,
  rustPlatform,
  xrt,
  xrt-plugin-amdxdna,
}:
let
  version = "1.0.14";
  cargoDeps = rustPlatform.importCargoLock {
    lockFile = ./Cargo.lock;
  };
  # Tarballs upstream's ExternalProject would download at build time (pinned in src/cmake/Flm*Codecs.cmake)
  opus = fetchurl {
    url = "https://downloads.xiph.org/releases/opus/opus-1.6.1.tar.gz";
    sha256 = "6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1";
  };
  ogg = fetchurl {
    url = "https://github.com/xiph/ogg/releases/download/v1.3.6/libogg-1.3.6.tar.gz";
    sha256 = "83e6704730683d004d20e21b8f7f55dcb3383cdf84c0daedf30bde175f774638";
  };
  vorbis = fetchurl {
    url = "https://github.com/xiph/vorbis/releases/download/v1.3.7/libvorbis-1.3.7.tar.gz";
    sha256 = "0e982409a9c3fc82ee06e08205b1355e5c6aa4c36bca58146ef399621b0ce5ab";
  };
  libjpeg-turbo = fetchurl {
    url = "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.2.0/libjpeg-turbo-3.2.0.tar.gz";
    sha256 = "6f30092cef9fb839779646608f4ee14ae3cbac989c47fa05e841b0841f09878e";
  };
  libwebp = fetchurl {
    url = "https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz";
    sha256 = "e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564";
  };
in
stdenv.mkDerivation {
  pname = "fastflowlm";
  inherit version;

  src = fetchFromGitHub {
    owner = "FastFlowLM";
    repo = "FastFlowLM";
    tag = "v${version}";
    hash = "sha256-Tr07spJwrazpKkGId2/ARInaNGGvfWk8U0mFIk/6amU=";
    fetchSubmodules = true;
  };

  sourceRoot = "source/src";

  postUnpack = ''
    # Copy Cargo.lock (missing from upstream) and set up vendored deps
    chmod -R u+w source/third_party/tokenizers-cpp/rust
    cp ${./Cargo.lock} source/third_party/tokenizers-cpp/rust/Cargo.lock
    mkdir -p source/third_party/tokenizers-cpp/rust/.cargo
    vendorDir=$(readlink -f ${cargoDeps})
    cat > source/third_party/tokenizers-cpp/rust/.cargo/config.toml <<EOF
    [source.crates-io]
    replace-with = "vendored-sources"

    [source.vendored-sources]
    directory = "$vendorDir"
    EOF
  '';

  nativeBuildInputs = [
    cmake
    ninja
    git
    pkg-config
    cargo
    rustc
  ];

  buildInputs = [
    boost
    curl
    ffmpeg
    fftw
    fftwFloat
    fftwLongDouble
    libdrm
    libuuid
    libedit
    xrt
    xrt-plugin-amdxdna
  ];

  postPatch = ''
    # Fix hardcoded XRT path
    find . -name "CMakeLists.txt" -exec sed -i \
      -e 's|/opt/xilinx/xrt|${xrt}|g' {} \;
    find . -name "*.cmake" -exec sed -i \
      -e 's|/opt/xilinx/xrt|${xrt}|g' {} \;
    # Remove the /usr/local/bin symlink creation block (nix handles PATH)
    sed -i '/NOT CMAKE_INSTALL_PREFIX STREQUAL.*usr.local/,/endif()/d' CMakeLists.txt
    # Point ExternalProject downloads at prefetched tarballs (no network in sandbox)
    sed -i \
      -e 's|"https://[^"]*/opus-1\.6\.1\.tar\.gz"|"file://${opus}"|' \
      -e 's|"https://[^"]*/libogg-1\.3\.6\.tar\.gz"|"file://${ogg}"|' \
      -e 's|"https://[^"]*/libvorbis-1\.3\.7\.tar\.gz"|"file://${vorbis}"|' \
      cmake/FlmAudioCodecs.cmake
    sed -i \
      -e 's|URL https://github.com/libjpeg-turbo/.*\.tar\.gz|URL file://${libjpeg-turbo}|' \
      -e 's|URL https://storage.googleapis.com/.*/libwebp-.*\.tar\.gz|URL file://${libwebp}|' \
      cmake/FlmImageCodecs.cmake
  '';

  cmakeFlags = [
    "-DCMAKE_INSTALL_PREFIX=${placeholder "out"}"
    "-DCMAKE_XCLBIN_PREFIX=${placeholder "out"}/share/flm"
    "-DFLM_VERSION=${version}"
    # Driver version check only applies to Windows
    "-DNPU_VERSION=dummy"
  ];

  hardeningDisable = [ "format" ];

  postInstall = ''
    # Flatten double-prefix if present
    if [ -d "$out/$out" ]; then
      cp -a "$out/$out"/* "$out/"
      rm -rf "$out/nix"
    fi
    # Remove vendored headers and cmake files
    rm -rf $out/include $out/lib/cmake
  '';

  # Precompiled .so libs (e.g. libgemma_npu.so) link against libgomp but
  # ship without an RPATH. Patch them so the GCC runtime is found.
  postFixup = ''
    for so in $out/lib/*.so; do
      [ -f "$so" ] || continue
      patchelf --add-rpath "${stdenv.cc.cc.lib}/lib" "$so"
    done
  '';

  meta = with lib; {
    description = "Run LLMs on AMD Ryzen AI NPUs";
    homepage = "https://www.fastflowlm.com/";
    license = with licenses; [
      mit
      unfree
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "flm";
  };
}
