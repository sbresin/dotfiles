#!/usr/bin/env bash
# Update xrt-plugin-amdxdna from amd/xdna-driver tags
set -euo pipefail
cd "$(dirname "$0")/../../.."

latest=$(git ls-remote --tags --sort=-v:refname https://github.com/amd/xdna-driver.git \
  | grep -oP 'refs/tags/\K[0-9]+\.[0-9]+\.[0-9]+$' | head -1)

current=$(grep -oP "version = \"\K[^\"]*" nix/packages/xrt-plugin-amdxdna/package.nix)

if [[ "$latest" == "$current" ]]; then
  echo "xrt-plugin-amdxdna: already up to date ($current)"
  exit 0
fi

echo "xrt-plugin-amdxdna: $current -> $latest"
sed -i "s|version = \"$current\"|version = \"$latest\"|" nix/packages/xrt-plugin-amdxdna/package.nix
nix-update xrt-plugin-amdxdna --flake --override-filename nix/packages/xrt-plugin-amdxdna/package.nix --version=skip

echo "xrt-plugin-amdxdna updated to $latest"
