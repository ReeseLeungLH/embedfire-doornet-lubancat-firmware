#!/bin/sh
# DoorNet1 PWM fan temperature control (userspace, no kernel rebuild)
# PWM: pwmchip0 (ff1b0020.pwm), 25kHz period=40000ns, duty 0..40000
PERIOD=40000
PWM=/sys/class/pwm/pwmchip0/pwm0
TZ=/sys/class/thermal/thermal_zone0/temp
LOG=/tmp/doornet1-fan.log

[ -d "$PWM" ] || { echo 0 > /sys/class/pwm/pwmchip0/export 2>/dev/null; }
sleep 1
[ -w "$PWM/duty_cycle" ] || { echo "pwm0 not available" >> "$LOG"; exit 1; }
echo "$PERIOD" > "$PWM/period"

duty_for_temp() {
    t=$1
    if   [ "$t" -gt 65000 ]; then echo 40000
    elif [ "$t" -gt 60000 ]; then echo 28000
    elif [ "$t" -gt 50000 ]; then echo 20000
    elif [ "$t" -gt 40000 ]; then echo 8000
    else echo 0
    fi
}

last=-1
while true; do
    [ -r "$TZ" ] || { sleep 30; continue; }
    temp=$(cat "$TZ")
    duty=$(duty_for_temp "$temp")
    if [ "$duty" != "$last" ]; then
        echo "$duty" > "$PWM/duty_cycle"
        echo "$(date '+%F %T') temp=$temp duty=$duty" >> "$LOG"
        last=$duty
    fi
    sleep 30
done
