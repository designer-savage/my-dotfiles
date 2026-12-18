#!/usr/bin/env bash
set -eu
umask 077
state=${XDG_RUNTIME_DIR:?}/hypridle-backlight
exec 9>"$state.lock"
flock 9

case ${1-} in
    dim)
        [[ -e $state ]] && exit 0
        IFS=, read -r device class current percent maximum < <(brightnessctl -c backlight -m)
        [[ $class == backlight && $current =~ ^[0-9]+$ ]] || exit 1
        ((current > 1)) || exit 0
        target=$((current / 2))
        printf '%s %d %d\n' "$device" "$current" "$target" > "$state.tmp"
        mv -f "$state.tmp" "$state"
        brightnessctl -q -c backlight -d "$device" set "$target" || { rm -f "$state"; exit 1; }
        ;;
    restore)
        [[ -f $state ]] || exit 0
        read -r device original target < "$state"
        current=$(brightnessctl -c backlight -d "$device" get)
        # A manual adjustment made while dimmed takes precedence.
        if [[ $current == "$target" ]]; then
            brightnessctl -q -c backlight -d "$device" set "$original"
        fi
        rm -f "$state"
        ;;
    *) exit 2 ;;
esac
