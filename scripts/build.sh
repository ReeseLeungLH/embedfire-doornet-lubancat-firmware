#!/bin/sh
# One-shot DoorNet1 OpenWrt build from official source.
#
# Phases: prepare (clone v25.12.5) -> patch -> config -> compile -> package.
# NOTE ON REPRODUCIBILITY: the delivered R1-fastboot firmware was built from a
# locally modified U-Boot package tree (PKG_VERSION=2024.10, PKG_HASH=skip, with
# doornet1 files injected into the tarball). This script reproduces that setup
# from scratch. If U-Boot packaging differs from pristine OpenWrt, the script
# installs a verified U-Boot Makefile into the package dir before building.
#
# Env:
#   WORKDIR   - where to put the OpenWrt source tree (default: ./build/openwrt)
#   JOBS      - make -j value (default: nproc)
#   PROXY     - optional http proxy for GitHub/codeload, e.g. http://host:port
#   SKIP_SYNC - set to 1 to reuse existing source tree
set -e

HERE="$(cd $(dirname $0)/.. && pwd)"
WORKDIR="${WORKDIR:-$HERE/build/openwrt}"
JOBS="${JOBS:-$(nproc)}"
OPENWRT_TAG="v25.12.5"
OPENWRT_URL="https://github.com/openwrt/openwrt.git"

export http_proxy="${PROXY:-$http_proxy}"
export https_proxy="${PROXY:-$https_proxy}"

say() { echo "[build] $*"; }

# ---------- 1. prepare source ----------
if [ ! -d "$WORKDIR/.git" ]; then
  mkdir -p "$(dirname "$WORKDIR")"
  say "cloning OpenWrt $OPENWRT_TAG"
  git clone --depth 1 --branch "$OPENWRT_TAG" "$OPENWRT_URL" "$WORKDIR"
fi
cd "$WORKDIR"

# ---------- 2. apply DoorNet1 source patches ----------
say "applying DoorNet1 source patches"
for p in "$HERE"/patches/0*.patch; do
  [ -f "$p" ] || continue
  case "$(basename "$p")" in
    0006-*) continue ;;  # kernel config fragment, applied below
  esac
  patch -p1 --forward < "$p" || { echo "patch failed: $p"; exit 1; }
done

# DTS is auto-discovered via DEVICE_DTS = rk3328-<device-suffix>; files/ is an
# overlay copied into the kernel source tree before build. No kernel dts Makefile
# edit is needed.
cp "$HERE/files/rk3328-doornet1.dts" \
   target/linux/rockchip/files/arch/arm64/boot/dts/rockchip/rk3328-doornet1.dts
cp "$HERE/patches/doornet1.bootscript" target/linux/rockchip/image/doornet1.bootscript

# Install the verified U-Boot package Makefile (PKG_HASH=skip, doornet1 target).
cp "$HERE/files/uboot/uboot-rockchip-Makefile" package/boot/uboot-rockchip/Makefile
# Use exactly the two U-Boot patches our working tree carries. Remove any
# stock patches from a pristine clone (they target a different source version
# and would fail to apply), then install our verified pair.
rm -f package/boot/uboot-rockchip/patches/*.patch
cp "$HERE"/patches/uboot/*.patch package/boot/uboot-rockchip/patches/ 2>/dev/null || true

# ---------- 3. repack U-Boot tarball (adds doornet1 defconfig/DTS, 115200) ----------
say "repacking U-Boot tarball"
"$HERE/scripts/repack-uboot-tarball.sh" "$WORKDIR"

# ---------- 4. configure ----------
say "generating .config from config.seed"
cp "$HERE/config/config.seed" .config
make olddefconfig >/dev/null 2>&1

# Force DoorNet1 device selection (oldconfig may reset to default device)
python3 - <<'PY'
import re
p='.config'
s=open(p).read()
s=re.sub(r'^CONFIG_TARGET_rockchip_armv8_DEVICE_\w+=y$', '', s, flags=re.M)
s += '\nCONFIG_TARGET_rockchip_armv8_DEVICE_embedfire_doornet1=y\n'
open(p,'w').write(s)
PY
make olddefconfig >/dev/null 2>&1

# Disable relocatable kernel (RELR) - mandatory for 6.12 to boot on RK3328.
# Applied via target/linux/rockchip/config-default so it survives olddefconfig.
say "applying norelocatable kernel config"
KC=target/linux/rockchip/config-default
if ! grep -q '^# CONFIG_RELOCATABLE is not set' "$KC" 2>/dev/null; then
  printf '\n# DoorNet1: 6.12 relocatable kernel hangs on RK3328\n# CONFIG_RELOCATABLE is not set\n# CONFIG_RELR is not set\n' >> "$KC"
fi
make olddefconfig >/dev/null 2>&1

# ---------- 5. compile ----------
say "compiling with -j$JOBS"
make -j"$JOBS" IGNORE_ERRORS=1

# ---------- 6. locate output ----------
OUT="$(find bin/targets/rockchip/armv8 -name '*doornet1*sysupgrade.img.gz' 2>/dev/null | head -1)"
[ -n "$OUT" ] || { echo "ABORT: no doornet1 sysupgrade image found"; exit 1; }
say "built: $OUT ($(sha256sum "$OUT" | cut -d' ' -f1))"
