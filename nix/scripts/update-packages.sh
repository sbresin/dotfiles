#!/usr/bin/env bash
# Update all custom packages with streaming output.
# Usage: update-packages.sh [custom|nix-update|all]
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FLAKE_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$FLAKE_DIR" || exit 1

# Make nix emit build logs even when stdout is a pipe (not a TTY).
# warn-dirty suppresses repeated "Git tree is dirty" noise.
export NIX_CONFIG=$'print-build-logs = true\nwarn-dirty = false'

LOGDIR=$(mktemp -d -t update-packages-XXXX)
echo "logs: $LOGDIR"

# ── Package manifests ────────────────────────────────────────────────
# Custom update scripts: "name:./path/to/update.sh"
CUSTOM_PKGS=(
  "sf-cli:./nix/packages/sf-cli/update.sh"
  "xrt:./nix/packages/xrt/update.sh"
  "xrt-plugin-amdxdna:./nix/packages/xrt-plugin-amdxdna/update.sh"
  "fastflowlm:./nix/packages/fastflowlm/update.sh"
  "opencode2:./nix/packages/opencode2/update.sh"
  "fastly-bin:./nix/packages/fastly-bin/update.sh"
  "eden:./nix/packages/eden/update.sh"
)

# nix-update packages: "attr:relative/path/to/file.nix:extra args"
# The third field is optional and word-split into extra nix-update flags.
NIX_UPDATE_PKGS=(
  "chrome-devtools-mcp:nix/packages/chrome-devtools-mcp/package.nix:"
  "docs-mcp-server:nix/packages/docs-mcp-server/package.nix:"
  "rusty-psn:nix/packages/rusty-psn/default.nix:"
  "oclif:nix/packages/oclif/default.nix:"
  "razer-cli:nix/packages/razer-cli/default.nix:"
  "apple-emoji-linux:nix/packages/apple-emoji-linux/default.nix:"
  "duckstation:nix/packages/duckstation/default.nix:"
  "nxpress:nix/packages/nxpress/default.nix:"
)

# ── Results arrays ───────────────────────────────────────────────────
failed=()
succeeded=()
skipped=()

# ── Watchdog: prints elapsed time if no output for 30s ───────────────
watchdog() {
  local log=$1 start=$SECONDS
  while sleep 30; do
    local mtime
    mtime=$(stat -c %Y "$log" 2>/dev/null || echo 0)
    if (( $(date +%s) - mtime >= 30 )); then
      printf '  ⋯ %ds elapsed, no output\n' $((SECONDS - start))
    fi
  done
}

# Kill any in-flight watchdog on exit/interrupt so it can't outlive us.
WATCHDOG_PID=""
stop_watchdog() {
  [[ -n $WATCHDOG_PID ]] && kill "$WATCHDOG_PID" 2>/dev/null
  [[ -n $WATCHDOG_PID ]] && wait "$WATCHDOG_PID" 2>/dev/null
  WATCHDOG_PID=""
  return 0
}
trap 'stop_watchdog; exit 130' INT TERM
trap stop_watchdog EXIT

# ── Step runner: streams output with prefix, captures to log ─────────
run_step() {
  local pkg=$1; shift
  local log=$LOGDIR/$pkg.log
  local start=$SECONDS

  printf '\n\033[1m── %s ──\033[0m\n' "$pkg"

  watchdog "$log" &
  WATCHDOG_PID=$!

  # Run command, tee to log, prefix each line
  ( "$@" 2>&1; echo $? >"$log.rc" ) | tee "$log" | sed -u "s/^/  $pkg │ /"

  stop_watchdog

  local rc
  rc=$(<"$log.rc")
  local secs=$((SECONDS - start))

  if [[ $rc -eq 0 ]]; then
    # Classify: skipped or succeeded
    if grep -qiE 'already up to date|no changes|no update|skipping' "$log"; then
      skipped+=("$pkg")
      printf '  \033[33m⊘ %s — up to date (%ds)\033[0m\n' "$pkg" "$secs"
    else
      succeeded+=("$pkg")
      printf '  \033[32m✔ %s — updated (%ds)\033[0m\n' "$pkg" "$secs"
    fi
  else
    failed+=("$pkg")
    printf '  \033[31m✖ %s — FAILED (%ds) — see %s\033[0m\n' "$pkg" "$secs" "$log"
  fi
}

# ── Run custom update scripts ────────────────────────────────────────
run_custom() {
  for entry in "${CUSTOM_PKGS[@]}"; do
    local pkg="${entry%%:*}"
    local script="${entry#*:}"
    run_step "$pkg" "$script"
  done
}

# ── Run nix-update packages ──────────────────────────────────────────
run_nix_update() {
  for entry in "${NIX_UPDATE_PKGS[@]}"; do
    local pkg file extra
    IFS=: read -r pkg file extra <<<"$entry"
    # shellcheck disable=SC2086 # extra is intentionally word-split
    run_step "$pkg" nix-update "$pkg" --flake --override-filename "$file" ${extra:-}
  done
}

# ── Summary ──────────────────────────────────────────────────────────
print_summary() {
  echo
  echo "══════════════════════════════════════"
  echo " results"
  echo "══════════════════════════════════════"
  [[ ${#succeeded[@]} -gt 0 ]] && echo " updated:    ${succeeded[*]}"
  [[ ${#skipped[@]}   -gt 0 ]] && echo " up to date: ${skipped[*]}"
  [[ ${#failed[@]}    -gt 0 ]] && echo " failed:     ${failed[*]}"
  echo "══════════════════════════════════════"
  echo " logs: $LOGDIR"
  echo "══════════════════════════════════════"
}

# ── Main ─────────────────────────────────────────────────────────────
mode=${1:-all}

case $mode in
  custom)
    run_custom
    ;;
  nix-update)
    run_nix_update
    ;;
  all)
    run_custom
    run_nix_update
    ;;
  *)
    echo "Usage: $0 [custom|nix-update|all]" >&2
    exit 1
    ;;
esac

print_summary

[[ ${#failed[@]} -gt 0 ]] && exit 1 || exit 0
