#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLAKE_DIR="$(cd "$SCRIPT_DIR/../../.." && pwd)"
DEFAULT_NIX="$SCRIPT_DIR/default.nix"

# Pin to the latest v2.* tag so a future major doesn't get picked up silently.
echo "Fetching latest opencode v2 tag..."
VERSION=$(git ls-remote --tags --refs https://github.com/anomalyco/opencode 'v2.*' \
  | awk -F/ '{print $3}' | sort -V | tail -1)
VERSION="${VERSION#v}"

if [[ -z "$VERSION" ]]; then
  echo "ERROR: no v2 tag found" >&2
  exit 1
fi

CURRENT=$(grep -oP 'version = "\K[^"]+' "$DEFAULT_NIX" | head -1)
if [[ "$VERSION" == "$CURRENT" ]]; then
  echo "Already up to date (v$VERSION)"
  exit 0
fi

echo "Updating opencode2: $CURRENT -> $VERSION"
cd "$FLAKE_DIR"
nix-update opencode2 --flake --override-filename "$DEFAULT_NIX" \
  --version "$VERSION" -s node_modules
