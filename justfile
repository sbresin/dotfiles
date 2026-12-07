# dotfiles task runner
# usage: just <recipe>          — run a recipe
#        just --list             — list all recipes
#        just update-pkg <name>  — update a single package

# ── Formatting & Validation ──────────────────────────────────────────

# format all nix files
fmt:
	nix fmt

# run flake checks
check:
	nix flake check

# ── Flake Updates ────────────────────────────────────────────────────

# update all flake inputs
update-flake:
	nix flake update

# update nixpkgs-unstable to newest rev where PACKAGES are cached
update-flake-cached +PACKAGES:
	nix-cached-update {{PACKAGES}}

# ── Package Updates ──────────────────────────────────────────────────

# update a single package via nix-update (pass extra args after name)
[no-exit-message]
update-pkg PKG *ARGS:
	#!/usr/bin/env bash
	set -euo pipefail
	file="nix/packages/{{PKG}}/default.nix"
	[[ -f "nix/packages/{{PKG}}/package.nix" ]] && file="nix/packages/{{PKG}}/package.nix"
	nix-update "{{PKG}}" --flake --override-filename "$file" {{ARGS}}

# update Eden nightly (custom script uses the latest release, not tag ordering)
update-eden:
	./nix/packages/eden/update.sh

# update opencode v2 (custom script: picks latest v2.* tag)
update-opencode2:
	./nix/packages/opencode2/update.sh

# update sf-cli (custom script)
update-sf-cli:
	./nix/packages/sf-cli/update.sh

# update xrt (custom script)
update-xrt:
	./nix/packages/xrt/update.sh

# update xrt-plugin-amdxdna (custom script)
update-xrt-plugin-amdxdna:
	./nix/packages/xrt-plugin-amdxdna/update.sh

# update fastly-bin (custom script: per-arch hashes)
update-fastly-bin:
	./nix/packages/fastly-bin/update.sh

# update fastflowlm (custom script)
update-fastflowlm:
	./nix/packages/fastflowlm/update.sh

# update all packages that support nix-update
[no-exit-message]
update-nix-update-pkgs:
	./nix/scripts/update-packages.sh nix-update

# update ALL packages (nix-update + custom scripts)
[no-exit-message]
update-packages:
	./nix/scripts/update-packages.sh all

# update flake inputs, then ALL packages
[no-exit-message]
update: update-flake update-packages

# ── Build & Deploy ───────────────────────────────────────────────────

# rebuild NixOS system config
os *ARGS:
	nh os switch -a . -- {{ARGS}}

os-boot *ARGS:
	nh os boot -a . -- {{ARGS}}

# build locally and stage the next boot generation via the loopback Nix cache
os-boot-remote HOST TARGET:
	#!/usr/bin/env bash
	set -euo pipefail
	build_dir=$(mktemp -d)
	trap 'rm -f -- "$build_dir/system"; rmdir -- "$build_dir"' EXIT
	nh os build -H {{quote(HOST)}} --no-specialisation --out-link "$build_dir/system" .
	system=$(readlink -f "$build_dir/system")
	if [[ ! $system =~ ^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+$ ]]; then
	    echo "Expected a Nix store path, got: $system" >&2
	    exit 1
	fi
	ssh -S none -a -t -o ExitOnForwardFailure=yes \
	    -R 127.0.0.1:5000:127.0.0.1:5000 -- {{quote(TARGET)}} \
	    "sudo -k sh -ec '
	        nix copy --from http://127.0.0.1:5000 --no-check-sigs \"\$1\"
	        exec nixos-rebuild boot --no-reexec --store-path \"\$1\"
	    ' sh '$system'"

# rebuild home-manager config
home *ARGS:
	nh home switch . {{ARGS}}

# Set up local English/German dictation for this user (downloads the model once).
hex-setup:
	printf '%s\n' '{"shortcut_mode":"hold","transcription_device":"auto"}' | hex settings apply -
	hex labs on live-typing
	hex model install nemotron_3_5_asr --language auto

# build a specific host without switching
build HOST:
	nix build '.#nixosConfigurations.{{HOST}}.config.system.build.toplevel'

# ── Stow ─────────────────────────────────────────────────────────────

# opencode is excluded from stow (via .stow-local-ignore) and symlinked
# as a directory so that its auto-installed node_modules resolves
# correctly for custom tool imports.
[private]
ensure-opencode-symlink:
	#!/usr/bin/env bash
	set -euo pipefail
	target="$HOME/.config/opencode"
	source="$HOME/workspace/dotfiles/stow/dot-config/opencode"
	if [[ -L "$target" ]]; then
		exit 0
	fi
	if [[ -d "$target" ]]; then
		echo "warning: replacing ~/.config/opencode directory with symlink"
		rm -rf "$target"
	fi
	ln -s "$source" "$target"

# symlink stow packages into $HOME
stow: ensure-opencode-symlink
	stow stow

# re-stow (prune dead symlinks + restow)
restow: ensure-opencode-symlink
	stow -R stow

# remove all stow symlinks
unstow:
	stow -D stow
	rm -f "$HOME/.config/opencode"
