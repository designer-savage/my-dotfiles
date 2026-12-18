#!/usr/bin/bash
# Индикатор частоты обновления экрана для waybar (custom-модуль).
# Толкается сигналом RTMIN+11 из ~/.local/bin/hypr-monitor-hz.sh при каждой
# смене режима (бинд SUPER+H, событие зарядки), поэтому опрос по таймеру не нужен.
#
# class=manual — частота понижена вручную через SUPER+H,
# class=auto   — базовое состояние: 120 Гц всегда, питание не учитывается.

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    HYPRLAND_INSTANCE_SIGNATURE=$(ls "$RUNTIME_DIR/hypr/" 2>/dev/null | head -1)
fi
export HYPRLAND_INSTANCE_SIGNATURE

HZ=$(hyprctl monitors -j 2>/dev/null | jq -er '.[] | select(.name == "eDP-1") | .refreshRate | round')
[ -z "$HZ" ] && { printf '{"text":""}\n'; exit 0; }

icon="<span font_family='Phosphor' size='13pt' rise='-3072'></span>"
if [ "$HZ" != 120 ] && [ -s "$RUNTIME_DIR/hypr-monitor-hz.override" ]; then
    printf '{"text":"%s   %sHz","class":"manual","tooltip":"%s Гц — вручную (SUPER+H)\\nПКМ — вернуть базовые 120 Гц"}\n' "$icon" "$HZ" "$HZ"
else
    printf '{"text":"%s   %sHz","class":"auto","tooltip":"%s Гц — базовая частота\\nSUPER+H переключает на 60 Гц вручную"}\n' "$icon" "$HZ" "$HZ"
fi
