#!/usr/bin/env bash
# Update XRT from Xilinx/XRT tags
set -euo pipefail
cd "$(dirname "$0")/../../.."

latest=$(git ls-remote --tags --sort=-v:refname https://github.com/Xilinx/XRT.git \
  | grep -oP 'refs/tags/\K[0-9]+\.[0-9]+\.[0-9]+$' | head -1)

current=$(grep -oP "version = \"\K[^\"]*" nix/packages/xrt/package.nix)

if [[ "$latest" == "$current" ]]; then
  echo "xrt: already up to date ($current)"
  exit 0
fi

echo "xrt: $current -> $latest"
sed -i "s|version = \"$current\"|version = \"$latest\"|" nix/packages/xrt/package.nix
nix-update xrt --flake --override-filename nix/packages/xrt/package.nix --version=skip

echo "xrt updated to $latest"
