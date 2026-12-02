#!/bin/sh
# DoorNet1 boot statistics: boot count + cumulative uptime (persistent across reboots)
STATE=/etc/doornet1-stats
mkdir -p "$STATE" 2>/dev/null
COUNT="$STATE/boot_count"
TOTAL="$STATE/total_seconds"
BASE="$STATE/base_seconds"
c=0
[ -f "$COUNT" ] && c=$(cat "$COUNT" 2>/dev/null)
c=$((c + 1))
echo "$c" > "$COUNT"
b=0
[ -f "$TOTAL" ] && b=$(cat "$TOTAL" 2>/dev/null)
echo "$b" > "$BASE"
while true; do
    up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
    [ -z "$up" ] && up=0
    b=$(cat "$BASE" 2>/dev/null)
    [ -z "$b" ] && b=0
    echo $((b + up)) > "$TOTAL"
    sleep 60
done
