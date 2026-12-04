#!/bin/sh
# Inject DoorNet1 extras (WiFi default-on, PWM fan control, boot stats, urngd autostart,
# LuCI rpcd permission fix, and the independent fan-control LuCI app)
# into a built ext4 rootfs partition image.
#
# This is the "post-build" step of the fastboot firmware. It operates on a raw ext4
# partition image using debugfs, so the kernel/bootchain stay byte-identical.
#
# Usage: inject-rootfs.sh <rootfs-ext4.img>
# Requires: debugfs (e2fsprogs)
set -e

P2="${1:?usage: inject-rootfs.sh <rootfs-ext4.img>}"
HERE="$(cd $(dirname $0)/.. && pwd)"
F="$HERE/files"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

command -v debugfs >/dev/null || { echo "ABORT: debugfs not found (apt install e2fsprogs)"; exit 1; }

# sanity: make sure this looks like our firmware
debugfs -R "stat /etc/banner" "$P2" >/dev/null 2>&1 || { echo "ABORT: no /etc/banner"; exit 1; }

cmdfile="$TMP/cmds"

# helper: write a host file to the image, ensuring exec mode when requested
inject_exec() {
  src="$1" dst="$2"
  debugfs -w -R "rm $dst" "$P2" >/dev/null 2>&1 || true
  echo "write $src $dst" >> "$cmdfile"
  echo "sif $dst mode 0100755" >> "$cmdfile"
}
inject_data() {
  src="$1" dst="$2"
  debugfs -w -R "rm $dst" "$P2" >/dev/null 2>&1 || true
  echo "write $src $dst" >> "$cmdfile"
}

: > "$cmdfile"

# --- rootfs extras (executables) ---
inject_exec "$F/usr/bin/rockchip-fan.sh"  /usr/bin/rockchip-fan.sh
inject_exec "$F/usr/bin/rockchip-stats.sh" /usr/bin/rockchip-stats.sh
inject_exec "$F/usr/bin/doornet1-stats"   /usr/bin/doornet1-stats

# --- config + rc.local ---
inject_data "$F/etc/config/wireless" /etc/config/wireless
inject_data "$F/etc/rc.local"        /etc/rc.local

# --- independent fan-control LuCI app (branch fuction/fan-control) ---
FAN="$F/luci/luci-app-doornet1-fan"
if [ -d "$FAN" ]; then
  # debugfs cannot create parent directories implicitly; ensure the view dir exists
  echo "mkdir /www/luci-static/resources/view/doornet1" >> "$cmdfile"
  inject_exec "$FAN/root/usr/bin/doornet1-fan-action" /usr/bin/doornet1-fan-action
  inject_data "$FAN/root/etc/config/doornet1-fan" /etc/config/doornet1-fan
  inject_data "$FAN/root/usr/share/luci/menu.d/luci-app-doornet1-fan.json" /usr/share/luci/menu.d/luci-app-doornet1-fan.json
  inject_data "$FAN/root/usr/share/rpcd/acl.d/luci-app-doornet1-fan.json" /usr/share/rpcd/acl.d/luci-app-doornet1-fan.json
  # ucode backend MUST NOT be world writable, otherwise rpcd ignores it
  inject_exec "$FAN/root/usr/share/rpcd/ucode/luci.doornet1-fan" /usr/share/rpcd/ucode/luci.doornet1-fan
  echo "sif /usr/share/rpcd/acl.d/luci-app-doornet1-fan.json mode 0100644" >> "$cmdfile"
  inject_data "$FAN/htdocs/luci-static/resources/view/doornet1/fan.js" /www/luci-static/resources/view/doornet1/fan.js
fi

# --- urngd (if built into the image by config.seed, autostart link is enough;
#     else copy a prebuilt binary via URNGB_BIN env var) ---
if [ -n "$URNGB_BIN" ] && [ -f "$URNGB_BIN" ]; then
  inject_exec "$URNGB_BIN" /sbin/urngd
fi
if [ -f "$F/etc/init.d/urngd" ]; then
  inject_exec "$F/etc/init.d/urngd" /etc/init.d/urngd
fi
# NOTE: config.seed enables CONFIG_PACKAGE_urngd=y, so the compiled rootfs
# already ships /etc/rc.d/S00urngd -> ../init.d/urngd. Re-creating it here
# leaves an unattached inode in debugfs, so we do NOT symlink it again.

# --- LuCI rpcd permission fix (prevent getFeatures -32000) ---
echo "sif /usr/share/rpcd/ucode/luci mode 0100755" >> "$cmdfile"
# apply known ACL json files to 0644 — tolerate absence
for j in luci-app-firewall.json luci-app-package-manager.json luci-base.json luci-compat.json \
         luci-mod-dashboard.json luci-mod-network.json luci-mod-status-index.json \
         luci-mod-status.json luci-mod-system.json; do
  echo "sif /usr/share/rpcd/acl.d/$j mode 0100644" >> "$cmdfile"
done

debugfs -w -f "$cmdfile" "$P2" >/dev/null 2>&1
echo "Injected DoorNet1 extras into $P2"
