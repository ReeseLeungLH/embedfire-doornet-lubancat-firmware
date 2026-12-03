#!/bin/sh
# Inject OPTIONAL DoorNet1 system optimizations into an ext4 rootfs image.
#
# This script is intentionally separate from scripts/inject-rootfs.sh (the cloud
# team owns that path). It never touches .github/, build.sh, package-firmware.sh,
# qa/, the kernel or bootchain. Nothing is enabled unless an operator explicitly
# injects this bundle and, for logging, verifies the diag mount.
#
# What is injected (offline, via debugfs):
#   /etc/sysctl.d/90-doornet1-optimized.conf   network + SD-write tuning (sysctl init START=11)
#   /etc/uci-defaults/90-doornet1-logging      first-boot log persistence/rotation defaults
#   /usr/bin/doornet1-boot-audit               read-only startup audit
#   /usr/bin/doornet1-opt-status               read-only status snapshot
#   /usr/bin/doornet1-logrotate                manual rotation for non-logread logs
#
# What is NOT injected:
#   - SSH/WiFi/uhttpd security settings (O1: requires user decision + fallback)
#   - WiFi band/WPA changes (O3) and driver pruning (O5: cloud-build scope)
#   - any credential, proxy address or device-specific secret
#
# Usage: inject-optimizations.sh <rootfs-ext4.img>
# Requires: debugfs (e2fsprogs)
set -eu

P2=${1:?usage: inject-optimizations.sh <rootfs-ext4.img>}
HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

command -v debugfs >/dev/null 2>&1 || { echo "ABORT: debugfs not found (host: apt install e2fsprogs)" >&2; exit 1; }
[ -f "$P2" ] || { echo "ABORT: rootfs image not found: $P2" >&2; exit 1; }
debugfs -R "stat /etc/banner" "$P2" >/dev/null 2>&1 || { echo "ABORT: image has no /etc/banner - wrong partition?" >&2; exit 1; }

CMDS="$TMP/cmds"
: > "$CMDS"

# debugfs mkdir cannot create a child before its parent exists; create parents first.
ensure_dir() {
  d="$1"
  debugfs -R "stat $d" "$P2" >/dev/null 2>&1 || printf 'mkdir %s\n' "$d" >> "$CMDS"
}
ensure_dir /etc
ensure_dir /usr
ensure_dir /etc/sysctl.d
ensure_dir /etc/uci-defaults
ensure_dir /usr/bin

add_exec() {
  src="$1"; dst="$2"
  [ -f "$src" ] || { echo "ABORT: missing source file $src" >&2; exit 1; }
  debugfs -w -R "rm $dst" "$P2" >/dev/null 2>&1 || true
  printf 'write %s %s\n' "$src" "$dst" >> "$CMDS"
  printf 'sif %s mode 0100755\n' "$dst" >> "$CMDS"
}

add_data() {
  src="$1"; dst="$2"
  [ -f "$src" ] || { echo "ABORT: missing source file $src" >&2; exit 1; }
  debugfs -w -R "rm $dst" "$P2" >/dev/null 2>&1 || true
  printf 'write %s %s\n' "$src" "$dst" >> "$CMDS"
  printf 'sif %s mode 0100644\n' "$dst" >> "$CMDS"
}

add_data "$HERE/sysctl.d/90-doornet1-optimized.conf" /etc/sysctl.d/90-doornet1-optimized.conf
add_exec "$HERE/etc/uci-defaults/90-doornet1-logging" /etc/uci-defaults/90-doornet1-logging
add_exec "$HERE/usr/bin/doornet1-boot-audit" /usr/bin/doornet1-boot-audit
add_exec "$HERE/usr/bin/doornet1-opt-status" /usr/bin/doornet1-opt-status
add_exec "$HERE/usr/bin/doornet1-logrotate" /usr/bin/doornet1-logrotate

debugfs -w -f "$CMDS" "$P2" >/dev/null 2>&1
echo "Injected OPTIONAL DoorNet1 optimizations into $P2"
echo "Not enabled automatically: review docs/SYSTEM_OPTIMIZATIONS.md before using."
