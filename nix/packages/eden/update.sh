#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."

# Tags all reference the same commit, so nix-update's tag discovery misses new releases.
latest=$(curl -fsSL https://git.eden-emu.dev/api/v1/repos/eden-ci/nightly/releases/latest \
  | jq -er '.tag_name | capture("^v(?<version>[0-9]+\\.[0-9a-f]{10})$").version')
nix-update eden --flake --override-filename nix/packages/eden/default.nix --version="$latest"
