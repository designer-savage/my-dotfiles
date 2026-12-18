#!/usr/bin/env bash
set -eu
unit=hypr-caffeine.service
exec 9>"${XDG_RUNTIME_DIR:?}/hypr-caffeine.lock"
flock 9
if systemctl --user is-active --quiet "$unit"; then
    systemctl --user stop "$unit"
    message="Автогашение экрана снова активно"
else
    systemd-run --user --quiet --collect --unit="$unit" --property=PartOf=hyprland-session.target \
        --property=Type=exec systemd-inhibit --what=idle --mode=block --who=Caffeine \
        --why="Экран должен оставаться включённым" sleep infinity
    ~/.config/scripts/idle-brightness.sh restore
    message="Экран не будет гаснуть"
fi
pkill -RTMIN+10 -x waybar || :
notify-send -a caffeine -i preferences-desktop-screensaver Caffeine "$message"
