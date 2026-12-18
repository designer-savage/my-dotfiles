hl.on("hyprland.start", function()
    -- Unlock reveal: awww-daemon goes first with --no-cache so unlock-reveal.sh
    -- can fade from black -> blurred wallpaper -> sharp wallpaper cleanly.
    hl.exec_cmd("awww-daemon --no-cache")

    hl.exec_cmd("xrdb -merge ~/.Xresources")
    hl.exec_cmd("~/.config/scripts/battery_notify.sh")
    hl.exec_cmd("~/.config/scripts/wifi-autoswitch.sh")

    -- wal -R -n only re-exports the palette files (the wallpaper stages of
    -- the reveal do not need it, the bars wait for it). The reveal script
    -- replaces restore-wallpaper.sh AND starts waybar, start-quickshell.sh and
    -- swaync itself, 200 ms after the wallpaper starts to resolve, so they do
    -- not appear over a black screen. restore-wallpaper.sh still exists.
    hl.exec_cmd("wal -R -n")
    hl.exec_cmd("~/.local/bin/unlock-reveal.sh")
    -- Watchdog, independent of the reveal script (missing, broken, killed
    -- with -9, hung): after 8 s whatever is not running gets started (the daemon too), and a
    -- wallpaper that is still the daemon's black colour is restored. The
    -- reveal normally finishes within ~1 s, so this is a no-op.
    hl.exec_cmd([[bash -c 'sleep 8; pgrep -x awww-daemon >/dev/null || setsid -f awww-daemon --no-cache; pgrep -x waybar >/dev/null || setsid -f waybar; pgrep -x quickshell >/dev/null || ~/.local/bin/start-quickshell.sh; pgrep -x swaync >/dev/null || setsid -f swaync; awww query 2>/dev/null | grep -q "image:" || ~/.local/bin/restore-wallpaper.sh']])

    hl.exec_cmd("dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("systemctl --user start hyprland-session.target")
    hl.exec_cmd("mpd-mpris")
    -- libinput-gestures.service handles the three-finger fixed-step swipe.
    -- Do not register Hyprland's interactive workspace gesture as well.
    hl.exec_cmd("bash -c 'sleep 3 && nmcli networking connectivity check | grep -q full && kdeconnect-indicator'")
    hl.exec_cmd("hypridle")
    -- hypr-monitor-hz-watch.sh отсюда убран: он сбрасывал частоту на 60 Гц
    -- при отключении зарядки. Теперь 120 Гц держатся всегда, снизить можно
    -- только вручную через SUPER+H.
end)
