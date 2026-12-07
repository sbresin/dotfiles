# sebes dotfiles + nix config

this is only for myself and not yet documented and really usable for others.
you can look around, but it may be better to just asks me. :smile:

this is using nix for things where it makes sense and just stow symlinks for the rest,
especially things where the nix abstractions don't really add value.
theres lots of devenv setup, some nix derivations (packages), etc.

## todo

### dev env

- nixOS virtual machine and utm as better dev setup
- fzf shell integration for xonsh
  - plus modal like menu to choose picker
- xonsh transient prompt

### laptop

- pipewire + bluetooth (codec setup, tweaks etc.)
- autoEq things
- xwayland hidpi patch (if still needed)
- stylix ?

## terminal

emulator: **WezTerm**

- lua configuration with excellent documentation
- friendly and responsive maintainer
- cross platform and very nice feature set (search, quick select mode, copy mode, ssh client)
- kitty maintainer is a d\*\*k
- no tmux, because i have to learn too much new stuff already and wezterm already has a multiplexer

shell: **xonsh**

- because it's kinda cool
- interactive features matter more to me than scripting
- extending with python is powerful

## usage

- `nh os switch -a ~/workspace/dotfiles/`
- `nh home switch -a ~/workspace/dotfiles/`
- `cd ~/workspace/dotfiles && stow --verbose --restow stow`

The shared NixOS configuration sets up the `nix-community` binary cache. To
use that cache from a fresh installer or another machine, configure it in the
Nix settings of the machine doing the build.

## Local password files

Before activating `blade15`, `MONDO-1504`, or `pi-server`, provision
`/persistent/secrets/root-password-hash` and
`/persistent/secrets/sebe-password-hash` on that host. `homelab` only uses the
second file; its root account stays locked. Each file must be owned by root,
mode `0600`, and contain one password hash. Generate fresh, distinct passwords
and keep the files out of Git and the Nix store.

## Secure Boot setup and recovery

This section covers initial Secure Boot setup and re-enrollment after a firmware
upgrade or key reset. Keys are managed by `sbctl` and stored in `/var/lib/sbctl`
(persisted via impermanence).

### Initial setup (fresh install)

Only run these commands on a new machine without existing keys:

```sh
# create signing keys (only once, ever)
sudo sbctl create-keys

# enable the secureboot module and rebuild
nh os switch -a ~/workspace/dotfiles/

# enter firmware Setup Mode (see below), then enroll
sudo sbctl enroll-keys --append --firmware-builtin --microsoft

# reboot, enable Secure Boot in firmware, verify
sudo sbctl status   # Secure Boot: Enabled
sudo sbctl verify   # all boot artifacts signed
```

### Re-enrollment after firmware upgrade

After a firmware upgrade, Secure Boot may be disabled or keys may need
re-enrollment. **Do not run `sbctl create-keys` or `sbctl rotate-keys`** unless
the private keys are compromised; the existing `/var/lib/sbctl` bundle is valid.

#### 1. Enter firmware Setup Mode

In UEFI/BIOS setup, look for **Security > Secure Boot > Clear/Delete Secure Boot
Keys** or **Delete All Secure Boot Variables**. This places firmware in Setup
Mode.

**Do not use "Restore Factory Keys"** — that restores vendor hierarchy and exits
Setup Mode.

#### 2. Remove immutable flag from efivars

`sbctl` will refuse to write if the kernel marks existing variables immutable:

```sh
nix shell nixpkgs#e2fsprogs -c sudo chattr -i \
  /sys/firmware/efi/efivars/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c \
  /sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
```

#### 3. Enroll keys

```sh
sudo sbctl enroll-keys --append --firmware-builtin --microsoft
```

This enrolls your keys while preserving Microsoft and firmware-builtin
certificates, allowing Microsoft-signed recovery media and firmware updates.

#### 4. Restore immutable flag

```sh
nix shell nixpkgs#e2fsprogs -c sudo chattr +i \
  /sys/firmware/efi/efivars/KEK-8be4df61-93ca-11d2-aa0d-00e098032b8c \
  /sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
```

#### 5. Verify and enable Secure Boot

```sh
sudo sbctl status   # Setup Mode: Disabled, Secure Boot: Disabled (until enabled in firmware)
sudo sbctl verify   # all EFI binaries should show signed
```

Reboot into firmware and enable Secure Boot. After reboot:

```sh
sudo sbctl status   # Secure Boot: Enabled
```

### Re-enroll TPM for LUKS auto-unlock

Only after Secure Boot is confirmed working. PCR 7 binds the TPM secret to the
Secure Boot policy; if Secure Boot is not correctly configured, unlock will
fail.

Identify the LUKS partition (the `crypto_LUKS` device, **not** the mapper):

```sh
lsblk -o NAME,FSTYPE,PARTLABEL | grep crypto_LUKS
```

| Host       | LUKS partition   |
|------------|------------------|
| MONDO-1504 | `/dev/nvme0n1p2` |
| blade15    | `/dev/nvme0n1p3` |

Enroll (replaces prior TPM2 slots; passphrase slots preserved):

```sh
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 --wipe-slot=tpm2 /dev/nvme0n1pX
```

You will need your LUKS passphrase to authorize this. Reboot and verify
automatic unlock works. Keep the passphrase available for recovery.

### OpenCore signing (blade15 only)

OpenCore EFI binaries must be signed with the db key:

```sh
./signOpenCore.sh
```

This script uses `sbsign` with keys from `/etc/secureboot/keys/db/`. Run after
updating OpenCore or its drivers.

### Add OpenCore to boot menu (blade15)

```sh
sudo efibootmgr --create --disk /dev/nvme0n1p1 --loader "\\EFI\\OC\\OpenCore.efi" --label "OpenCore"
```

## nvim plugins i need to checkout

- [lspkind.nvim](https://github.com/onsails/lspkind.nvim)
- [tailwindcss-colorizer-cmp](https://github.com/roobert/tailwindcss-colorizer-cmp.nvim)
- [rainbow-delimiters.nvim](https://github.com/hiphish/rainbow-delimiters.nvim)
- [markdown-preview.nvim](https://github.com/iamcco/markdown-preview.nvim)
- [otter.nvim](https://github.com/jmbuhr/otter.nvim)
- [nvim-neoclip.lua](https://github.com/AckslD/nvim-neoclip.lua)
- [zen-mode.nvim](https://github.com/folke/zen-mode.nvim)
- [nvim-nonicons](https://github.com/yamatsum/nvim-nonicons)
- [diffview](https://github.com/sindrets/diffview.nvim)
- Codewindow.nvim
- ssr.nvim
- hardtime.nvim
- goto-preview
- nvim-lspfuzzy
- rocks.nvim
- hop.nvim
- vim-be-good
- follow-md-links
