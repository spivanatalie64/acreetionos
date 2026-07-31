#!/usr/bin/env bash
# Refresh AcreetionOS build workspaces.
# Clears native work/out dirs; i686 chroot builds keep their cached
# chroot at ~/.cache/acreetionos/chroot32 (add -c to nuke that too).
set -e

if [[ "${1:-}" == "-c" ]]; then
    echo "==> Also removing cached 32-bit chroot..."
    sudo rm -rf "$HOME/.cache/acreetionos/chroot32"
fi

rm -rf work/ && rm -rf out/
