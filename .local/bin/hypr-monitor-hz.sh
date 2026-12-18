#!/usr/bin/bash
# Частота монитора eDP-1: всегда 120 Гц, независимо от питания.
#
# Раньше здесь было правило AC -> 120, батарея -> 60, и отдельный демон
# hypr-monitor-hz-watch.sh дёргал --reset на каждое подключение зарядки.
# Из-за этого 120 Гц сбрасывались сами, без спроса. Автопереключение убрано:
# 120 Гц — базовое состояние, снизить можно только руками через --toggle.
#
#   (без аргументов) — применить override, если он есть, иначе 120
#   --toggle         — переключить 60 <-> 120 вручную и поставить override
#   --reset          — снять override и вернуться к 120

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
OVERRIDE="$RUNTIME_DIR/hypr-monitor-hz.override"

if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
    HYPRLAND_INSTANCE_SIGNATURE=$(ls "$RUNTIME_DIR/hypr/" 2>/dev/null | head -1)
fi
[ -z "$HYPRLAND_INSTANCE_SIGNATURE" ] && exit 1
export HYPRLAND_INSTANCE_SIGNATURE

# Клики, Super+H и хук reload могут прийти одновременно.
exec 9>"$RUNTIME_DIR/hypr-monitor-hz.lock" || exit 1
flock 9 || exit 1
current=$(hyprctl monitors -j 2>/dev/null | jq -er '.[] | select(.name == "eDP-1") | .refreshRate | round') || exit 1

target=120
case "${1:-}" in
    --toggle)
        [[ "$current" == 120 ]] && target=60
        ;;
    --reset) ;;
    "")
        if [[ -s "$OVERRIDE" ]] && IFS= read -r saved < "$OVERRIDE" && [[ "$saved" == 60 ]]; then
            target=60
        fi
        ;;
    *) exit 2 ;;
esac

if [[ "$current" != "$target" ]]; then
    hyprctl eval "hl.monitor({ output = \"eDP-1\", mode = \"2560x1600@${target}\", position = \"0x0\", scale = 1.0 })" >/dev/null || exit 1
    sleep 0.3  # Дать композитору применить режим перед обновлением Waybar.
fi

if [[ "${1:-}" == --toggle && "$target" == 60 ]]; then
    printf '%s\n' "$target" > "$OVERRIDE" || exit 1
elif [[ "${1:-}" == --reset || "${1:-}" == --toggle ]]; then
    rm -f "$OVERRIDE" || exit 1
fi
pkill -RTMIN+11 -u "$UID" -x waybar 2>/dev/null || :
if [[ "${1:-}" == --toggle ]]; then
    mode="Базовая частота"
    [[ "$target" == 60 ]] && mode="Ручной режим"
    notify-send -h string:x-canonical-private-synchronous:hz "Монитор: ${target} Гц" "$mode"
fi
