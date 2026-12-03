#!/bin/sh
# One-shot DoorNet1 OpenWrt build from official source.
#
# Phases: prepare (clone v25.12.5) -> patch -> config -> compile -> package.
# NOTE ON REPRODUCIBILITY: the delivered R1-fastboot firmware was built from a
# locally modified U-Boot package tree.
#
# Env:
#   WORKDIR   - where to put the OpenWrt source tree (default: ./build/openwrt)
#   JOBS      - make -j value (default: nproc)
#   SKIP_SYNC - set to 1 to reuse existing source tree
set -e

HERE="$(cd $(dirname $0)/.. && pwd)"
WORKDIR="${WORKDIR:-$HERE/build/openwrt}"
JOBS="${JOBS:-$(nproc)}"
OPENWRT_TAG="v25.12.5"
OPENWRT_URL="https://github.com/openwrt/openwrt.git"

# GitHub Actions runners have direct access; no proxy needed. If a proxy is
# required, export http_proxy/https_proxy before calling this script.
# GNU tar's configure refuses to run as root unless this is set; both GitHub
# Actions runners and the local verification container run as root.
export FORCE_UNSAFE_CONFIGURE=1
say() { echo "[build] $*"; }

# ---------- 1. prepare source ----------
# A cached build/openwrt can be a non-empty directory without a valid .git
# (partial/failed clone from an earlier run). Recreate it before cloning.
if [ ! -d "$WORKDIR/.git" ]; then
  if [ -d "$WORKDIR" ]; then
    say "removing incomplete source tree at $WORKDIR"
    rm -rf "$WORKDIR"
  fi
  mkdir -p "$(dirname "$WORKDIR")"
  say "cloning OpenWrt $OPENWRT_TAG"
  git clone --depth 1 --branch "$OPENWRT_TAG" "$OPENWRT_URL" "$WORKDIR" || {
    [ -d "$WORKDIR/.git" ] || rm -rf "$WORKDIR"
    say "clone failed, retrying once"
    git clone --depth 1 --branch "$OPENWRT_TAG" "$OPENWRT_URL" "$WORKDIR"
  }
fi
cd "$WORKDIR"

# ---------- 1b. init feeds (LuCI / WiFi drivers live here) ----------
# A fresh clone has no package/feeds/ links. Without this, olddefconfig silently
# drops every feed-provided symbol (luci, kmod-rtw88-8821cu, ...) and the built
# image would lack LuCI/WiFi. The cache keeps feeds fast on rebuilds.
if [ ! -d package/feeds/luci ]; then
  say "updating and installing feeds"
  ok=0
  for attempt in 1 2 3; do
    if ./scripts/feeds update -a && ./scripts/feeds install -a; then
      ok=1
      break
    fi
    say "feed update/install failed (attempt $attempt), retrying"
    sleep 5
  done
  [ "$ok" -eq 1 ] || { echo "ABORT: feeds update/install failed after 3 attempts"; exit 1; }
fi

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
# edit is needed. The overlay dir does NOT exist in a pristine OpenWrt clone,
# so create it explicitly (this was the cause of an early cloud build failure).
mkdir -p target/linux/rockchip/files/arch/arm64/boot/dts/rockchip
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
# A raw config.seed lacks CONFIG_HAVE_DOT_CONFIG; running olddefconfig on it
# invokes interactive menuconfig in pristine trees and hangs forever. OpenWrt
# 25.12 has no top-level olddefconfig target, so use the supported defconfig
# followed by oldconfig to normalize the generated config non-interactively.
make defconfig >/dev/null 2>&1
make oldconfig >/dev/null 2>&1

# Force DoorNet1 device selection (oldconfig may reset to default device)
python3 - <<'PY'
import re
p='.config'
s=open(p).read()
s=re.sub(r'^CONFIG_TARGET_rockchip_armv8_DEVICE_\w+=y$', '', s, flags=re.M)
s += '\nCONFIG_TARGET_rockchip_armv8_DEVICE_embedfire_doornet1=y\n'
open(p,'w').write(s)
PY
make oldconfig >/dev/null 2>&1

# Disable relocatable kernel (RELR) - mandatory for 6.12 to boot on RK3328.
# The arch config lives in target/linux/rockchip/armv8/config-6.12 on pristine
# OpenWrt (config-default does not exist there). Set the symbol in .config
# AFTER oldconfig so it is not overwritten by a later config refresh call.
say "applying norelocatable kernel config"
python3 - <<'PY'
p='.config'
s=open(p).read()
s=s.replace('CONFIG_RELOCATABLE=y', '# CONFIG_RELOCATABLE is not set')
s=s.replace('CONFIG_RELR=y', '# CONFIG_RELR is not set')
open(p,'w').write(s)
PY
# Do NOT refresh config after this: it would re-enable the symbols.
grep -E 'CONFIG_RELOCATABLE|CONFIG_RELR' .config | head -4

# ---------- 5. compile ----------
say "compiling with -j$JOBS"
# Do not use IGNORE_ERRORS: it hides failed packages and can produce a broken
# image that "succeeds" without LuCI/WiFi/urngd. A cloud build must fail loudly.
make -j"$JOBS"

# ---------- 6. locate output ----------
OUT="$(find bin/targets/rockchip/armv8 -name '*doornet1*sysupgrade.img.gz' 2>/dev/null | head -1)"
[ -n "$OUT" ] || { echo "ABORT: no doornet1 sysupgrade image found"; exit 1; }
say "built: $OUT ($(sha256sum "$OUT" | cut -d' ' -f1))"
