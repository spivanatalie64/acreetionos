#!/usr/bin/env bash
#
# ╔══════════════════════════════════════════════════════════════════╗
# ║  AcreetionOS — main ISO build entry point                        ║
# ║                                                                  ║
# ║  Usage:                                                          ║
# ║    ./build.sh                    → x86_64 ISO (native)           ║
# ║    ACR_ARCH=i686 ./build.sh      → i686 ISO (via archlinux32     ║
# ║                                    chroot, like Acreetium SSE2)   ║
# ║                                                                  ║
# ║  ACR_ARCH is passed through to mkarchiso.sh which does the       ║
# ║  heavy lifting (detection + chroot bootstrap for 32-bit).        ║
# ╚══════════════════════════════════════════════════════════════════╝

set -e

# Detect target arch the same way mkarchiso.sh does, so users get
# a nice early hint (and so refresh.sh knows which workdir to clear)
_ACR_ARCH="${ACR_ARCH:-$(uname -m)}"
case "${_ACR_ARCH}" in
    i386|i486|i586|i686) _ACR_ARCH="i686" ;;
    amd64) _ACR_ARCH="x86_64" ;;
esac

echo "==> AcreetionOS build for architecture: ${_ACR_ARCH}"

./refresh.sh -j && ACR_ARCH="${_ACR_ARCH}" ./mkarchiso.sh

if [[ "${_ACR_ARCH}" != "i686" ]]; then
    # x86_64 native builds leave a work dir behind; clean it up.
    # (i686 builds manage their own chroot work dir.)
    # sudo rm /var/cache/pacman/pkg/*
    sudo rm -rf ./work
fi
