#!/usr/bin/env bash
#
# ╔══════════════════════════════════════════════════════════════════╗
# ║  AcreetionOS — multi-architecture ISO builder                    ║
# ║                                                                  ║
# ║  "Arch Linux, made approachable." — now on every architecture.   ║
# ║                                                                  ║
# ║  ★ HOW THIS BUILDER WORKS:                                       ║
# ║                                                                  ║
# ║  Tier 1 — x86_64 (default):                                      ║
# ║    Builds the ISO natively on the build host.                    ║
# ║                                                                  ║
# ║  Tier 2 — i686 (32-bit, 2001+ hardware):                         ║
# ║    Set ACR_ARCH=i686 to build a 32-bit ISO.                      ║
# ║    ╔═══════════════════════════════════════════════════════════╗ ║
# ║    ║  This creates a TEMPORARY 32-BIT ARCH LINUX CHROOT using  ║ ║
# ║    ║  archlinux32.org (i686 is alive and well!) via pacstrap   ║ ║
# ║    ║  and systemd-nspawn — exactly like Acreetium's SSE2       ║ ║
# ║    ║  build. We bootstrap a fresh 32-bit Arch environment,     ║ ║
# ║    ║  install archiso + build deps, and compile the ISO        ║ ║
# ║    ║  natively inside.                                         ║ ║
# ║    ║                                                           ║ ║
# ║    ║  You can watch the full build in real time —              ║ ║
# ║    ║  systemd-nspawn pipes all output to your terminal.        ║ ║
# ║    ║                                                           ║ ║
# ║    ║  The chroot lives at ~/.cache/acreetionos/chroot32/ and   ║ ║
# ║    ║  is reused between builds so deps don't get redownloaded. ║ ║
# ║    ║  Delete it with: rm -rf ~/.cache/acreetionos/chroot32     ║ ║
# ║    ╚═══════════════════════════════════════════════════════════╝ ║
# ║                                                                  ║
# ║  Usage:                                                          ║
# ║    ./build.sh                    → x86_64 ISO (native)           ║
# ║    ACR_ARCH=i686 ./build.sh      → i686 ISO (32-bit chroot)      ║
# ╚══════════════════════════════════════════════════════════════════╝
#
# This mirrors the architecture strategy from the Acreetium Browser
# PKGBUILD (thorium/): auto-detect, chroot for 32-bit, cache the chroot.

set -e -u

# ─── Config ───────────────────────────────────────────────────────────
_ACR_CHROOT32="${HOME}/.cache/acreetionos/chroot32"
_ACR_CHROOT32_MIRROR="http://mirror.archlinux32.org"

# ─── Auto-detect target architecture ─────────────────────────────────
# Same pattern as Acreetium's _detect_uarch(): ACR_ARCH override wins,
# otherwise detect from the host.
_detect_arch() {
    # Check if user explicitly wants an architecture
    if [[ -n "${ACR_ARCH:-}" ]]; then
        case "${ACR_ARCH}" in
            i386|i486|i586|i686) echo "i686" ;;
            x86_64|amd64) echo "x86_64" ;;
            *) echo "${ACR_ARCH}" ;;
        esac
        return
    fi

    # Check if we're on 32-bit native
    if [[ "$(uname -m)" =~ ^i[3-6]86$ ]]; then
        echo "i686"
        return
    fi

    echo "$(uname -m)"
}

# ─── Error helper ────────────────────────────────────────────────────
_die() {
    printf '[mkarchiso.sh] ERROR: %s\n' "${1}" >&2
    exit 1
}

# ─── Info helper ─────────────────────────────────────────────────────
_msg() {
    printf '[mkarchiso.sh] %s\n' "${1}"
}

# ─── i686: prepare the 32-bit archlinux32 chroot ────────────────────
_prepare_chroot32() {
    _msg ""
    _msg "╔══════════════════════════════════════════════════════════════════╗"
    _msg "║  ⚡ 32-bit i686 build detected!                                 ║"
    _msg "║                                                               ║"
    _msg "║  archlinux32.org keeps i686 alive! We bootstrap a fresh       ║"
    _msg "║  32-bit Arch Linux environment using pacstrap and             ║"
    _msg "║  systemd-nspawn, then build the AcreetionOS ISO natively      ║"
    _msg "║  inside it — same trick as Acreetium's SSE2 build.            ║"
    _msg "║                                                               ║"
    _msg "║  Chroot location: ${_ACR_CHROOT32}   ║"
    _msg "║  You will see the full build output in real time below.      ║"
    _msg "║  The chroot is reused between builds (deps are cached).      ║"
    _msg "║                                                               ║"
    _msg "║  To delete the chroot and start fresh:                       ║"
    _msg "║    sudo rm -rf ~/.cache/acreetionos/chroot32                 ║"
    _msg "╚══════════════════════════════════════════════════════════════════╝"
    _msg ""

    # Check for root — pacstrap needs it
    if [[ $EUID -ne 0 ]]; then
        _die "Building 32-bit i686 requires root for pacstrap + systemd-nspawn."
        _die "Run: ACR_ARCH=i686 sudo -E ./build.sh"
    fi

    # Check for arch-install-scripts (provides pacstrap)
    if ! command -v pacstrap &>/dev/null; then
        _die "pacstrap not found. Install arch-install-scripts:"
        _die "  sudo pacman -S arch-install-scripts"
    fi

    # Check for systemd-nspawn
    if ! command -v systemd-nspawn &>/dev/null; then
        _die "systemd-nspawn not found. Install systemd-container:"
        _die "  sudo pacman -S systemd-container"
    fi

    mkdir -p "${_ACR_CHROOT32}"

    # Bootstrap the 32-bit chroot if it doesn't exist or is empty
    if [[ ! -f "${_ACR_CHROOT32}/bin/bash" ]]; then
        _msg "📦 Bootstrapping 32-bit Arch Linux i686 chroot from archlinux32.org..."
        _msg ""
        _msg "    This will download the base i686 system (~200 MB) and install"
        _msg "    all ISO build dependencies. This happens once."
        _msg ""

        # Use linux32 to force i686 arch detection
        # NOTE: archlinux32 bundles the xorriso binary in libisoburn
        # (upstream Arch split it into a separate xorriso package)
        linux32 pacstrap -C /dev/stdin "${_ACR_CHROOT32}" base base-devel \
            archiso squashfs-tools dosfstools erofs-utils mtools libisoburn \
            libarchive grub edk2-shell syslinux arch-install-scripts \
            git python pacman-contrib 2>&1 << PACSTRAP
[options]
Architecture = i686
SigLevel = Never

[core]
Server = ${_ACR_CHROOT32_MIRROR}/i686/core

[community]
Server = ${_ACR_CHROOT32_MIRROR}/i686/community

[extra]
Server = ${_ACR_CHROOT32_MIRROR}/i686/extra
PACSTRAP

        if [[ $? -ne 0 ]]; then
            _die "Failed to bootstrap 32-bit chroot!"
            _die "Check: ${_ACR_CHROOT32}"
            _die "And archlinux32.org mirror availability."
        fi
        _msg "✅ 32-bit Arch Linux chroot bootstrapped!"
    else
        _msg "♻️  Reusing existing 32-bit chroot at ${_ACR_CHROOT32}"
        # Update the chroot packages
        _msg "📦 Updating 32-bit chroot packages..."
        linux32 systemd-nspawn -D "${_ACR_CHROOT32}" pacman -Syu --noconfirm 2>&1 | tail -10
    fi

    # Make sure archiso + build deps are present (in case the chroot is stale)
    _msg "📦 Ensuring ISO build dependencies are installed..."
    linux32 systemd-nspawn -D "${_ACR_CHROOT32}" \
        pacman -S --noconfirm --needed base-devel archiso squashfs-tools \
            dosfstools erofs-utils mtools libisoburn libarchive grub \
            edk2-shell syslinux arch-install-scripts git python \
            pacman-contrib 2>&1 | tail -10

    _msg "✅ 32-bit Arch Linux chroot ready."
}

# ─── i686: build the ISO inside the 32-bit chroot ───────────────────
_build_32bit_chroot() {
    _msg ""
    _msg "╔══════════════════════════════════════════════════════════════════╗"
    _msg "║  🔨 Building AcreetionOS ISO inside 32-bit Arch Linux chroot  ║"
    _msg "║                                                               ║"
    _msg "║  You are watching a native 32-bit i686 Arch Linux environment  ║"
    _msg "║  build the AcreetionOS ISO from source.                        ║"
    _msg "║                                                               ║"
    _msg "║  Chroot: ${_ACR_CHROOT32}   ║"
    _msg "╚══════════════════════════════════════════════════════════════════╝"
    _msg ""

    if [[ $EUID -ne 0 ]]; then
        _die "32-bit build requires root. Run: ACR_ARCH=i686 sudo -E ./build.sh"
    fi

    # Ensure the chroot exists and is up to date
    _prepare_chroot32

    # Work out paths
    local _profile_dir
    _profile_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local _out_dir="${_profile_dir}/../ISO"
    mkdir -p "${_out_dir}"

    # Bind-mount the profile source into the chroot so the build
    # output is accessible from the host
    _msg "🔗 Setting up bind mounts..."
    mkdir -p "${_ACR_CHROOT32}/build"
    mount --bind "${_profile_dir}" "${_ACR_CHROOT32}/build" 2>/dev/null || true
    mkdir -p "${_ACR_CHROOT32}/iso-out"
    mount --bind "${_out_dir}" "${_ACR_CHROOT32}/iso-out" 2>/dev/null || true

    # Make sure the work dir inside the chroot is clean
    linux32 systemd-nspawn -D "${_ACR_CHROOT32}" bash -c 'rm -rf /build/work /build/out' 2>&1 || true

    # Run the build inside the chroot
    _msg "🏗  BUILD IN PROGRESS — i686 TARGET"
    _msg ""
    _msg "    Hardware target: Pentium 4 / Athlon XP era (i686, 2001+)"
    _msg "    Chroot: archlinux32 i686"
    _msg ""
    _msg "    You are watching the build output in real time below."
    _msg ""

    linux32 systemd-nspawn -D "${_ACR_CHROOT32}" --as-pid2 \
        --setenv=ACR_ARCH=i686 \
        bash -c '
        set -e
        cd /build
        echo "=== i686 ISO build started at $(date) ==="
        mkarchiso -L AcreetionOS_XL -v -o /iso-out -w /build/work -C /build/pacman.conf.i686 /build
        echo "=== i686 ISO build finished at $(date) ==="
    ' 2>&1

    local _status=$?

    # Unmount bind mounts
    umount "${_ACR_CHROOT32}/build" 2>/dev/null || true
    umount "${_ACR_CHROOT32}/iso-out" 2>/dev/null || true

    if [[ ${_status} -ne 0 ]]; then
        _die "ISO build failed inside the 32-bit chroot (exit ${_status})."
    fi

    _msg ""
    _msg "╔══════════════════════════════════════════════════════════════════╗"
    _msg "║  ✅ 32-bit i686 ISO build complete!                           ║"
    _msg "║                                                               ║"
    _msg "║  Output: ${_out_dir}   ║"
    _msg "║                                                               ║"
    _msg "║  The 32-bit Arch Linux i686 chroot took up ~2+ GB of disk.    ║"
    _msg "║  It is cached for future builds so you do not redownload.     ║"
    _msg "╚══════════════════════════════════════════════════════════════════╝"
    _msg ""

    # Interactive prompt: ask if they want to keep the chroot
    echo ""
    echo -n "  🗑️  Remove the 32-bit build chroot to free disk space? (y/N): "
    read -r _acr_remove_chroot < /dev/tty 2>/dev/null || read -r _acr_remove_chroot
    echo ""

    case "${_acr_remove_chroot,,}" in
        y|yes)
            _msg "🗑️  Removing chroot at ${_ACR_CHROOT32}..."
            rm -rf "${_ACR_CHROOT32}"
            _msg "✅ Chroot removed. Freed ~2+ GB."
            _msg "   Next 32-bit build will re-bootstrap from scratch."
            ;;
        *)
            _msg "💾 Keeping chroot at ${_ACR_CHROOT32}"
            _msg "   Future 32-bit builds will reuse it (much faster)."
            _msg "   To remove manually: sudo rm -rf ~/.cache/acreetionos/chroot32"
            ;;
    esac
}

# ─── x86_64: native build (original behavior) ───────────────────────
_build_x86_64() {
    _msg "🖥️  Building x86_64 ISO natively on $(uname -m)..."

    # Clean equivalent of the original invocation:
    #   mkarchiso -L AcreetionOS_XL -v -o ../ISO . -C ./pacman.conf
    # (the old inline `export PACMAN_OPTS=...` and `--j$nproc` tokens
    #  were silently ignored by getopts; mkarchiso already passes
    #  --overwrite '*' to pacstrap itself.)
    mkarchiso -L AcreetionOS_XL -v -o ../ISO -C ./pacman.conf -w ./work .
}

# ─── Main ────────────────────────────────────────────────────────────
_arch="$(_detect_arch)"

_msg "🎯 Target architecture: ${_arch}"

case "${_arch}" in
    x86_64)
        _build_x86_64
        ;;
    i686)
        _build_32bit_chroot
        ;;
    aarch64|arm64)
        _die "aarch64 builds are not wired up yet. Patches welcome!"
        ;;
    *)
        _die "Unsupported architecture: ${_arch}"
        ;;
esac
