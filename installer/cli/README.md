# AcreetionOS Internet CLI Installer (Rust)

Rust CLI that installs AcreetionOS over the internet from any Arch live environment.

## Build

```sh
cargo build --release
# or via the build server:
local_server_build "cargo build --manifest-path installer/cli/Cargo.toml --release"
```

Binary: `installer/cli/target/release/acreetionos-installer` (~1.4 MB)

Requires on the live host: `parted`, `mkfs.fat`, `mkfs.ext4`, `partprobe`/`udevadm`, `pacstrap`, `genfstab`, `arch-chroot` (all present on Arch ISOs).

## Usage

```sh
sudo ./acreetionos-installer --help
sudo ./acreetionos-installer list-disks
sudo ./acreetionos-installer --dry-run --disk /dev/sda --yes
sudo ./acreetionos-installer --disk /dev/nvme0n1 --hostname acreetionos --username natalie --yes
```

Options: `--disk`, `--hostname`, `--username`, `--password`, `--locale`, `--timezone`, `--yes`, `--dry-run`.

`--dry-run` prints every destructive command without executing (verified on 192.168.0.238).

## What it does

1. Detects UEFI vs BIOS and partitions (GPT+ESP vs MBR), formats, mounts at `/mnt`.
2. `pacstrap` base set over the network (uses host's `pacman.conf` / AcreetionOS repo at `https://iso.acreetionos.org/...` if present).
3. `genfstab`, timezone/locale/hostname/user/sshd/NetworkManager, GRUB install (UEFI: `x86_64-efi` + `efibootmgr`, BIOS: `i386-pc`), unmount.

Reboot when done.

## Quick net-install one-liner (once published)

```sh
curl -L https://iso.acreetionos.org/installer/acreetionos-installer -o /tmp/ai && chmod +x /tmp/ai && sudo /tmp/ai --disk /dev/sda --yes
```
