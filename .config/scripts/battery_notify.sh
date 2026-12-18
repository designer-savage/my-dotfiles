#!/bin/bash

NOTIFIED_20=false
NOTIFIED_10=false

check_battery() {
    local battery charge status
    for battery in /sys/class/power_supply/BAT*; do
        [[ -r "$battery/status" && -r "$battery/capacity" ]] || continue
        IFS= read -r status < "$battery/status" || continue
        IFS= read -r charge < "$battery/capacity" || continue
        [[ "$charge" =~ ^[0-9]+$ ]] || continue

        if [[ "$status" == Charging || "$status" == Full ]]; then
            NOTIFIED_20=false
            NOTIFIED_10=false
        elif (( 10#$charge <= 10 )) && [[ "$NOTIFIED_10" == false ]]; then
            notify-send -u critical -i battery-caution "Критический заряд" "Осталось ${charge}% — подключи зарядку" -t 10000
            NOTIFIED_10=true
            NOTIFIED_20=true
        elif (( 10#$charge <= 20 )) && [[ "$NOTIFIED_20" == false ]]; then
            notify-send -u normal -i battery-low "Низкий заряд" "Осталось ${charge}%" -t 8000
            NOTIFIED_20=true
        fi
        return
    done
}

while true; do
    check_battery
    sleep 60
done
