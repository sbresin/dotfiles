# dotfiles

## Nix builds

Never build or activate a system configuration yourself. Ask the human to run it instead. That covers:

- `just os`, `just os-boot`, `just home`, `just build <host>`
- `nh os …`, `nh home …`, `nixos-rebuild …`, `home-manager switch`
- `nix build '.#nixosConfigurations.<host>…'` or any other `toplevel` / `homeConfigurations` build

Allowed:

- Package builds: `nix build .#<pkg>`, `just update-pkg …`, `just update-*`
- Evaluation and checks: `nix eval`, `nix fmt`, `nix flake check`

When you need a system build to verify a change, stop and tell the human which command to run.
