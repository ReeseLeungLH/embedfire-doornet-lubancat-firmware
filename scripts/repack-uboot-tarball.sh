#!/bin/sh
# Repack OpenWrt's u-boot-2024.10 tarball to add DoorNet1 support.
# The modified uboot-rockchip package has PKG_HASH:=skip and expects the DoorNet1
# defconfig/DTS inside the downloaded tarball. We inject them from files/uboot/.
#
# If the tarball is absent, it is downloaded from OpenWrt's own upstream mirror.
# Usage: repack-uboot-tarball.sh <OPENWRT_ROOT>
set -e

ROOT="${1:?usage: repack-uboot-tarball.sh <OPENWRT_ROOT>}"
FILES="$(cd $(dirname $0)/.. && pwd)/files/uboot"
TAR="$ROOT/dl/u-boot-2024.10.tar.bz2"
UBDIR="u-boot-2024.10"
MIRRORS="
  https://sources.openwrt.org/u-boot-2024.10.tar.bz2
  https://downloads.openwrt.org/sources/u-boot-2024.10.tar.bz2
  https://mirror.cyberbits.eu/u-boot/u-boot-2024.10.tar.bz2
"

[ -f "$FILES/doornet1-rk3328_defconfig" ] || { echo "ABORT: defconfig missing"; exit 1; }

# 1. fetch pristine tarball if needed (OpenWrt source mirrors first)
if [ ! -f "$TAR" ]; then
  mkdir -p "$ROOT/dl"
  ok=0
  for url in $MIRRORS; do
    echo "downloading pristine u-boot tarball from $url"
    if curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$TAR.tmp" "$url" \
       && tar -tjf "$TAR.tmp" >/dev/null 2>&1; then
      mv "$TAR.tmp" "$TAR"
      ok=1
      break
    fi
    rm -f "$TAR.tmp"
  done
  [ "$ok" -eq 1 ] || { echo "ABORT: failed to download u-boot tarball"; exit 1; }
fi
tar -tjf "$TAR" >/dev/null 2>&1 || { echo "ABORT: bad tarball"; exit 1; }

# 2. unpack, inject, repack
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
tar -xjf "$TAR" -C "$TMP"
[ -d "$TMP/$UBDIR" ] || { echo "ABORT: unexpected tarball layout"; exit 1; }

cp "$FILES/doornet1-rk3328_defconfig" "$TMP/$UBDIR/configs/doornet1-rk3328_defconfig"
cp "$FILES/rk3328-doornet1.dts" "$TMP/$UBDIR/arch/arm/dts/rk3328-doornet1.dts"
sed -i 's/CONFIG_BAUDRATE=1500000/CONFIG_BAUDRATE=115200/' \
  "$TMP/$UBDIR/configs/doornet1-rk3328_defconfig"

cp "$TAR" "$TAR.orig" 2>/dev/null || true
tar -cjf "$TAR" -C "$TMP" "$UBDIR"
echo "Repacked $TAR with DoorNet1 defconfig/DTS (baud=115200)"
