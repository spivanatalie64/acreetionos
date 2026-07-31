#!/usr/bin/env bash
# shellcheck disable=SC2034
#
# ╔══════════════════════════════════════════════════════════════════╗
# ║  AcreetionOS — multi-architecture ISO profile                    ║
# ║                                                                  ║
# ║  Architecture is auto-detected from the build host, but can be   ║
# ║  overridden with ACR_ARCH (same pattern as Acreetium's ACR_UA):  ║
# ║                                                                  ║
# ║    ACR_ARCH=x86_64  ./build.sh   → 64-bit ISO (default)          ║
# ║    ACR_ARCH=i686    ./build.sh   → 32-bit ISO via archlinux32    ║
# ║                                      chroot (pacstrap+nspawn)     ║
# ║                                                                  ║
# ║  When ACR_ARCH=i686, mkarchiso.sh bootstraps a cached 32-bit     ║
# ║  Arch Linux chroot from archlinux32.org and runs the whole       ║
# ║  ISO build inside it. x86_64 builds run natively.                ║
# ╚══════════════════════════════════════════════════════════════════╝

iso_name="AcreetionOS"
iso_label="acreetionOS_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="Acreetion OS"
iso_application="Acreetion OS Install Media"
iso_version="1.0"
install_dir="arch"
buildmodes=('iso')
# Long-form bootmodes for cross-version archiso compatibility:
# archiso 85 (archlinux32 i686 chroot) only supports these names,
# archiso 88 (host) supports both short and long forms.
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito' 'uefi-x64.grub.esp' 'uefi-x64.grub.eltorito' 'uefi-ia32.grub.esp' 'uefi-ia32.grub.eltorito')
# Dynamic arch — defaults to the build host's arch, override with ACR_ARCH
# (mirrors Acreetium's _detect_uarch() / ACR_UA pattern)
arch="${ACR_ARCH:-$(uname -m)}"
case "${arch}" in
    i386|i486|i586|i686) arch="i686" ;;
    amd64) arch="x86_64" ;;
esac
pacman_conf="pacman.conf"
# i686 builds use the archlinux32 mirror config (like Acreetium's SSE2
# pacstrap config). x86_64 keeps the normal config.
if [[ "${arch}" == "i686" ]]; then
    pacman_conf="pacman.conf.i686"
fi
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/root/customize_airootfs.sh"]="0:0:755"
  ["/root/.automated_script.sh"]="0:0:755"
  ["/root/.gnupg"]="0:0:700"
  ["/usr/local/bin/choose-mirror"]="0:0:755"
  ["/usr/local/bin/Installation_guide"]="0:0:755"
  ["/usr/local/bin/livecd-sound"]="0:0:755"
  ["/usr/bin/calamares"]="0:0:755"
#  ["/usr/lib/calamares/modules/*"]="0:0:755"
  ["/root/cinstall"]="0:0:755"
  ["/root/cinstall2"]="0:0:755"
  ["/root/zone"]="0:0:755"
  ["/usr/bin/fixkeys.sh"]="0:0:755"
  ["/usr/bin/dd.sh"]="0:0:755"
  ["/usr/local/bin/postinstall.sh"]="0:0:755"
  ["/usr/bin/calamares.sh"]="0:0:755"
  ["/usr/local/bin/preinstall"]="0:0:755"
  ["/usr/local/bin/stormos-final"]="0:0:755"
  ["/usr/bin/wifi-connection"]="0:0:755"
  ["/usr/local/bin/setup-displays.sh"]="0:0:755"
  ["/etc/NetworkManager/dispatcher.d/10-fix-static-method"]="0:0:755"
)
