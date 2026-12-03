#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_NIX="$SCRIPT_DIR/default.nix"

echo "Fetching latest fastly cli release..."
VERSION=$(curl -sf https://api.github.com/repos/fastly/cli/releases/latest | jq -r '.tag_name')
VERSION="${VERSION#v}"

CURRENT=$(grep -oP 'version = "\K[^"]+' "$DEFAULT_NIX" | head -1)
if [[ "$VERSION" == "$CURRENT" ]]; then
  echo "Already up to date (v$VERSION)"
  exit 0
fi

for arch in amd64 arm64; do
  url="https://github.com/fastly/cli/releases/download/v${VERSION}/fastly_v${VERSION}_linux-${arch}.tar.gz"
  hash=$(nix-prefetch-url --type sha256 "$url" | xargs nix hash to-sri --type sha256)
  sed -i "s|${arch} = \"sha256-.*\"|${arch} = \"${hash}\"|" "$DEFAULT_NIX"
done
sed -i "s|version = \".*\"|version = \"${VERSION}\"|" "$DEFAULT_NIX"

echo "Updated fastly-bin: v$CURRENT -> v$VERSION"
