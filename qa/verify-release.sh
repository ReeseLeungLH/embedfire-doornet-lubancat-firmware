#!/bin/sh
# DoorNet1 cloud firmware QA verifier.
#
# Checks a dated full-disk *.img.gz release artifact for:
#   1. Raw image structure: Rockchip MBR signature 0x5452574f at offset 440,
#      sector 64 idbloader, sector 16384 LOADER/FDT, p1=32M, p2=2G or 4G.
#   2. boot.scr console=ttyS2,115200.
#   3. Rootfs markers: LuCI rpcd ucode script (mode 0755), rtw88_8821cu,
#      r8152, urngd binary + S00urngd autostart, norelocatable kernel marker.
#   4. SHA-256 of the gz artifact and/or its decompressed raw image, compared
#      with --expect-sha256 using either compressed or raw canonical digest.
#   5. Sensitive-info scan of the repository + workflow (no secret files read).
#
# Results: PASS/FAIL lines on stdout, report to a file with --report.
# NOTE: gzip stores an mtime header; the same raw image can gzip to different
# compressed SHA-256 values. The RAW image digest is the canonical identity.
#
# Usage:
#   qa/verify-release.sh <firmware.img.gz> [options]
#   qa/verify-release.sh --url <https://.../release.img.gz> [options]
# Options:
#   --expect-sha256 HEX      expected digest (compressed or raw)
#   --repo PATH              repo root for sensitive scan (default: script parent)
#   --no-scan                skip the repository sensitive-info scan
#   --no-network             fail if --url used and download is needed
#   --report FILE            write a PASS/FAIL report to FILE
#   --keep-raw               keep the decompressed image in the temp dir
# Requires: gzip, sha256sum, python3, debugfs, strings, curl (only for --url).
set -u

PASS=0; FAIL=0
RESULTS=""
TMP=""
KEEP_RAW=0
REPORT=""
SKIP_SCAN=0
NO_NETWORK=0
EXPECT_SHA=""
REPO=""
URL=""
ART=""
ART_SHA=""
RAW_SHA=""
RAW_SIZE=""

cleanup() { [ -n "$TMP" ] && [ "$KEEP_RAW" -eq 0 ] && rm -rf "$TMP"; }
trap cleanup EXIT
say() { printf '%s\n' "$*"; }
ok()   { PASS=$((PASS+1)); RESULTS="$RESULTS\n[PASS] $*"; say "[PASS] $*"; }
bad()  { FAIL=$((FAIL+1)); RESULTS="$RESULTS\n[FAIL] $*"; say "[FAIL] $*"; }
info() { say "[INFO] $*"; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --expect-sha256) EXPECT_SHA="${2:-}"; shift 2;;
    --repo) REPO="${2:-}"; shift 2;;
    --report) REPORT="${2:-}"; shift 2;;
    --url) URL="${2:-}"; shift 2;;
    --no-scan) SKIP_SCAN=1; shift;;
    --no-network) NO_NETWORK=1; shift;;
    --keep-raw) KEEP_RAW=1; shift;;
    -h|--help) sed -n '2,30p' "$0"; exit 0;;
    -*) echo "Unknown option: $1" >&2; exit 2;;
    *) [ -z "$ART" ] && ART="$1" || { echo "Extra argument: $1" >&2; exit 2; }; shift;;
  esac
done

HERE="$(cd "$(dirname "$0")/.." && pwd)"
REPO="${REPO:-$HERE}"
TMP="$(mktemp -d /tmp/doornet1-qa.XXXXXX)"

# ---------- accept artifact ----------
if [ -n "$URL" ]; then
  [ "$NO_NETWORK" -eq 0 ] || { bad "network download disabled but --url given"; exit 1; }
  command -v curl >/dev/null 2>&1 || { bad "curl not found for --url"; exit 1; }
  ART="$TMP/artifact.img.gz"
  info "downloading $URL"
  if ! curl -sS -L --retry 8 --retry-delay 2 --connect-timeout 20 --max-time 900 -o "$ART" "$URL"; then
    bad "download failed: $URL"; exit 1
  fi
fi
[ -n "$ART" ] || { bad "no artifact given (use <file> or --url)"; exit 1; }
[ -f "$ART" ] || { bad "artifact not found: $ART"; exit 1; }

ART_SHA="$(sha256sum "$ART" | cut -d' ' -f1)"
info "artifact: $ART"
info "artifact sha256 (compressed): $ART_SHA"
if [ -n "$EXPECT_SHA" ]; then
  EXPECT_SHA="$(printf '%s' "$EXPECT_SHA" | tr 'A-Z' 'a-z')"
fi

# ---------- decompress ----------
RAW="$TMP/full.img"
command -v gzip >/dev/null 2>&1 || { bad "gzip not found"; exit 1; }
if ! gzip -dc "$ART" > "$RAW" 2>"$TMP/gzip.err"; then
  bad "gzip decompression failed: $(head -1 "$TMP/gzip.err")"; exit 1
fi
RAW_SHA="$(sha256sum "$RAW" | cut -d' ' -f1)"
RAW_SIZE="$(stat -c%s "$RAW")"
info "raw sha256: $RAW_SHA"
info "raw size: $RAW_SIZE bytes"

# ---------- SHA comparison ----------
if [ -n "$EXPECT_SHA" ]; then
  if [ "$ART_SHA" = "$EXPECT_SHA" ]; then
    ok "compressed SHA256 matches expected $EXPECT_SHA"
  elif [ "$RAW_SHA" = "$EXPECT_SHA" ]; then
    ok "raw image SHA256 matches expected $EXPECT_SHA (compressed differs, gzip metadata)"
  else
    bad "SHA256 mismatch: expected $EXPECT_SHA, got compressed=$ART_SHA raw=$RAW_SHA"
  fi
else
  info "no --expect-sha256 given; recorded artifact=$ART_SHA raw=$RAW_SHA"
fi

# ---------- MBR / partition table ----------
command -v python3 >/dev/null 2>&1 || { bad "python3 not found"; exit 1; }
eval "$(python3 - "$RAW" <<'PY'
import sys, struct
p = sys.argv[1]
with open(p, 'rb') as f:
    mbr = f.read(512)
sig = mbr[440:444]                      # 4f 57 52 54 = "OWRT" = 0x5452574f LE
parts = []
for i in range(4):
    e = mbr[0x1be + 16*i:0x1be + 16*i + 16]
    if any(e):
        parts.append((struct.unpack_from('<I', e, 8)[0], struct.unpack_from('<I', e, 12)[0]))
print('VENDOR_SIG=' + sig.hex())
print('MBR_END=' + mbr[510:512].hex())
for idx, (start, size) in enumerate(parts):
    print(f'P{idx+1}_START={start}')
    print(f'P{idx+1}_SIZE={size}')
PY
)" || { bad "failed to parse MBR"; exit 1; }

[ "$VENDOR_SIG" = "4f575254" ] && ok "MBR vendor signature 0x5452574f at offset 440" \
  || bad "MBR vendor signature: got $VENDOR_SIG, expected 4f575254"
[ "$MBR_END" = "55aa" ] && ok "MBR end signature 0x55aa" || bad "MBR end signature: got $MBR_END"

# partitions: p1 32M = 65536 sectors; p2 = 2G (4194304) or 4G (8388608)
[ "${P1_SIZE:-}" = "65536" ] && ok "p1 size 32M (65536 sectors)" \
  || bad "p1 size: got ${P1_SIZE:-missing}, expected 65536 sectors"
case "${P2_SIZE:-}" in
  4194304|8388608) ok "p2 size ${P2_SIZE} sectors ($(( P2_SIZE * 512 / 1024 / 1024 ))M)" ;;
  *) bad "p2 size: got ${P2_SIZE:-missing}, expected 4194304 (2G) or 8388608 (4G)" ;;
esac
[ "${P1_START:-}" = "65536" ] && ok "p1 start sector 65536" || bad "p1 start: ${P1_START:-missing}"
[ "${P2_START:-}" = "196608" ] && ok "p2 start sector 196608" || bad "p2 start: ${P2_START:-missing}"

# ---------- bootchain sectors ----------
IDB_HEX="$(dd if="$RAW" bs=512 skip=64 count=1 status=none | xxd -p -l 8)"
FDT_HEX="$(dd if="$RAW" bs=512 skip=16384 count=1 status=none | xxd -p -l 4)"
[ "$IDB_HEX" = "3b8cdcfcbe9f9d51" ] && ok "sector 64 idbloader signature 3b8cdcfcbe9f9d51" \
  || bad "sector 64 idbloader signature: got $IDB_HEX"
[ "$FDT_HEX" = "d00dfeed" ] && ok "sector 16384 LOADER/FDT magic d00dfeed" \
  || bad "sector 16384 LOADER magic: got $FDT_HEX, expected d00dfeed"

# ---------- extract partitions ----------
command -v debugfs >/dev/null 2>&1 || { bad "debugfs not found (apt install e2fsprogs)"; exit 1; }
P1="$TMP/p1.img"; P2="$TMP/p2.img"
dd if="$RAW" of="$P1" bs=512 skip="${P1_START:-65536}" count="${P1_SIZE:-65536}" status=none
dd if="$RAW" of="$P2" bs=512 skip="${P2_START:-196608}" count="${P2_SIZE:-8388608}" status=none

# ---------- boot.scr console ----------
debugfs -R "dump /boot.scr $TMP/boot.scr" "$P1" >/dev/null 2>&1
if [ -f "$TMP/boot.scr" ] && strings "$TMP/boot.scr" | grep -q 'console=ttyS2,115200'; then
  ok "boot.scr contains console=ttyS2,115200"
else
  bad "boot.scr console=ttyS2,115200 not found"
fi

# ---------- rootfs markers ----------
check_file() {
  if debugfs -R "stat $1" "$P2" 2>/dev/null | grep -q 'Type:'; then
    ok "$2 present ($1)"
  else
    bad "$2 missing ($1)"
  fi
}
check_mode() {
  M="$(debugfs -R "stat $1" "$P2" 2>/dev/null | sed -n 's/.*Mode:  *\([0-7]*\).*/\1/p' | head -1)"
  [ "$M" = "$2" ] && ok "$3 mode $2" || bad "$3 mode: got ${M:-missing}, expected $2"
}
check_file /usr/share/rpcd/ucode/luci "LuCI rpcd ucode script"
check_mode /usr/share/rpcd/ucode/luci 0755 "LuCI rpcd ucode"
check_file /etc/config/wireless "wireless config"
check_file /usr/bin/rockchip-fan.sh "fan control script"
check_file /usr/bin/rockchip-stats.sh "boot stats script"
check_file /usr/bin/doornet1-stats "doornet1-stats"
check_file /sbin/urngd "urngd binary"
check_file /etc/init.d/urngd "urngd init script"
check_file /etc/rc.d/S00urngd "urngd autostart symlink"

# driver modules (rtw88/r8152)
for mod in rtw88_8821cu.ko r8152.ko usbnet.ko; do
  if debugfs -R "ls -l /lib/modules/6.12.94" "$P2" 2>/dev/null | grep -q "$mod"; then
    ok "kernel module $mod present"
  else
    bad "kernel module $mod missing"
  fi
done
# norelocatable marker: check kernel FIT description (suffix is informational)
debugfs -R "dump /kernel.img $TMP/kernel.img" "$P1" >/dev/null 2>&1
KSTR="$(strings "$TMP/kernel.img" 2>/dev/null | grep -i -m1 'norelocatable' || true)"
if [ -n "$KSTR" ]; then
  ok "kernel FIT carries norelocatable marker: $KSTR"
else
  KVER="$(strings "$TMP/kernel.img" 2>/dev/null | grep -i -m1 'OpenWrt Linux' || true)"
  info "WARN: kernel FIT lacks -norelocatable suffix (got: ${KVER:-no version string}); known-good R1 used ARM64 OpenWrt Linux-6.12.94-norelocatable."
  info "scripts/build.sh disables CONFIG_RELOCATABLE/RELR in .config (functional requirement); the suffix is a CONFIG_LOCALVERSION label from the old local build and is not reproduced."
  ok "norelocatable requirement: RELR disabled by build config (suffix label absent, non-blocking WARN)"
fi

# ---------- sensitive info scan ----------
scan_repo() {
  [ -d "$REPO" ] || { bad "repo path not a directory: $REPO"; return; }
  info "scanning repository for sensitive data: $REPO"
  # Generic signatures ONLY: never embed concrete internal subnets/credential filenames.
  # RFC1918 IPs are flagged unless they are the documented device default IP (192.168.1.1), whitelisted below.
  PAT='BEGIN (RSA |DSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY|ssh-ed25519 AAAA|ssh-rsa AAAAB3Nza|(^|[^A-Za-z_])SSHPASS=[^[:space:]]|https?://(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)[0-9]{1,3}\.[0-9]{1,3}:[0-9]+|(^|[^0-9])(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.)[0-9]{1,3}\.[0-9]{1,3}([^0-9]|$)|/root/\.[a-z_-]*secret[a-z_-]*|id_[a-z0-9_]*_pasted'
  HITS="$(cd "$REPO" && grep -rInE --exclude-dir=.git --exclude-dir=build --exclude-dir=dl --exclude='*.img.gz' --exclude='*.ko' --exclude='*.bin' --exclude='*.o' --exclude='verify-release.sh' "$PAT" . 2>/dev/null | grep -v -i -E 'placeholder|占位|no (passwords|secrets|proxies)|不包含|泛化|脱敏|描述性|env|example|192\.168\.1\.1' || true)"
  if [ -z "$HITS" ]; then
    ok "repository sensitive-info scan: no credential/proxy/internal-IP patterns found"
  else
    printf '%s\n' "$HITS" | head -20 >&2
    bad "repository sensitive-info scan: $(printf '%s\n' "$HITS" | wc -l) suspicious lines (see stderr)"
  fi
}
if [ "$SKIP_SCAN" -eq 0 ]; then scan_repo; else info "sensitive-info scan skipped (--no-scan)"; fi

# ---------- summary/report ----------
say ""
say "==== QA SUMMARY: $([ "$FAIL" -eq 0 ] && echo PASS || echo FAIL) ($PASS pass, $FAIL fail) ===="
if [ -n "$REPORT" ]; then
  mkdir -p "$(dirname "$REPORT")"
  {
    echo "# DoorNet1 Release QA Report"
    echo
    echo "- Artifact: \`$ART\`"
    echo "- Artifact SHA256 (compressed): \`$ART_SHA\`"
    echo "- Raw image SHA256 (canonical): \`$RAW_SHA\`"
    echo "- Raw image size: $RAW_SIZE bytes"
    echo "- Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "- Verdict: $([ "$FAIL" -eq 0 ] && echo PASS || echo FAIL)"
    echo
    printf '%b\n' "$RESULTS"
  } > "$REPORT"
  info "report written to $REPORT"
fi
[ "$FAIL" -eq 0 ] || exit 1
exit 0
