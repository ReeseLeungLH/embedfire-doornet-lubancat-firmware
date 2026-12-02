#!/bin/sh
# Package a freshly built DoorNet1 sysupgrade image into a flashable, dated
# full-disk firmware with all post-build enhancements injected into p2.
#
# Steps:
#   1. gunzip the built *-ext4-sysupgrade.img.gz into a raw full-disk image
#   2. extract p2 (ext4 rootfs) by exact sector count from the MBR
#   3. inject-rootfs.sh (WiFi-on, fan control, boot stats, rpcd perms, urngd autostart)
#   4. write p2 back into the full-disk image
#   5. gzip -9 into a dated artifact and print its SHA-256
#
# Usage: package-firmware.sh <sysupgrade.img.gz> <outdir>
# Requires: debugfs (e2fsprogs), fdisk, gzip, python3
set -e

SRC="${1:?usage: package-firmware.sh <sysupgrade.img.gz> <outdir>}"
OUTDIR="${2:?usage: package-firmware.sh <sysupgrade.img.gz> <outdir>}"
HERE="$(cd $(dirname $0)/.. && pwd)"
STAMP="${DATESTAMP:-$(date +%Y%m%d)}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

command -v debugfs >/dev/null || { echo "ABORT: debugfs not found"; exit 1; }
[ -f "$SRC" ] || { echo "ABORT: $SRC missing"; exit 1; }
mkdir -p "$OUTDIR"

# 1. decompress (sysupgrade images carry appended metadata -> gzip exits 2
#    with "trailing garbage ignored" although the stream itself is complete)
RAW="$TMP/full.img"
gzip -dc "$SRC" > "$RAW" 2>/dev/null || [ $? -eq 2 ] || exit 1

# 2. read p2 start/size sectors from MBR (partition 2 = offset 0x1be + 16)
read -r P2START P2SIZE <<EOF
$(python3 - "$RAW" <<'PY'
import sys, struct
with open(sys.argv[1], 'rb') as f:
    f.seek(0x1be + 16)
    e = f.read(16)
start = struct.unpack_from('<I', e, 8)[0]
size  = struct.unpack_from('<I', e, 12)[0]
print(start, size)
PY
)
EOF
echo "[pkg] p2 start=$P2START size=$P2SIZE sectors"

P2="$TMP/p2.img"
dd if="$RAW" of="$P2" bs=512 skip="$P2START" count="$P2SIZE" status=none

# 3. inject enhancements
"$HERE/scripts/inject-rootfs.sh" "$P2"

# 4. write back (exact count; conv=notrunc keeps p1/bootchain and p3 intact)
dd if="$P2" of="$RAW" bs=512 seek="$P2START" count="$P2SIZE" conv=notrunc status=none

# 5. dated artifact
NAME="doornet1-R1-full-fastboot-${STAMP}.img.gz"
OUT="$OUTDIR/$NAME"
gzip -9 -c "$RAW" > "$OUT"
echo "[pkg] artifact: $OUT"
echo "[pkg] sha256: $(sha256sum "$OUT" | cut -d' ' -f1)"
echo "$OUT"
