#!/bin/bash
# Apply wallpaper: transition → wal → postprocess
# Usage: wallpaper-apply.sh /path/to/image
#
# The transition is a plain crossfade on the same terms as unlock-reveal.sh:
# 120 fps (the panel's rate; awww defaults to 30) and the theme's easeOut
# bezier. It used to be `-t any -d 2`, a circle growing from a random point
# for two seconds at 30 fps.
#
# Theming takes ~0.3 s with a cached palette, so the bar and panels change
# colour while the fade is still running.

if [ -z "$1" ] || [ ! -f "$1" ]; then
    echo "Usage: wallpaper-apply.sh /path/to/image" >&2
    exit 1
fi

wall=$(readlink -f "$1")
run_dir="${XDG_RUNTIME_DIR:-/tmp}"

# Mashing SUPER+SHIFT+W used to run several chains at once, and they finished
# in any order: `awww img` decodes on the client side (~0.3 s, longer for a
# big PNG), so the screen, the `current` link and the palette could each end
# up on a different wallpaper. Two locks keep them in step:
#
#   img.lock  held from "I am the latest" until this run's awww img exits, so
#             images reach the daemon in the same order as the token below.
#             awww inherits fd 8 and keeps the lock; the script drops its own
#             copy, so theming still runs in parallel with the decode.
#   theme.lock serialises wal + postprocess; a run overtaken while waiting
#             skips them, the newer run will theme.
exec 8>"$run_dir/wallpaper-apply.img.lock"
flock 8

token="$$.$EPOCHREALTIME"
echo "$token" > "$run_dir/wallpaper-apply.latest"
ln -sfn "$wall" "$HOME/wallpapers/current"

awww img "$wall" \
    --transition-type fade \
    --transition-duration 0.6 \
    --transition-fps 120 \
    --transition-bezier 0.25,0.75,0.25,1 &
exec 8>&-

exec 9>"$run_dir/wallpaper-apply.theme.lock"
flock 9
[ "$(cat "$run_dir/wallpaper-apply.latest" 2>/dev/null)" = "$token" ] || exit 0

# -e: skip pywal's environment reload (xrdb, plus pgrep for i3 / sway /
# polybar / kitty remote control, none of which apply), ~55 ms. The xrdb
# merge is redone in the background by wal-postprocess.sh. Terminal colours
# still change live: those are escape sequences, not part of -e.
wal -i "$wall" -n -q -e
# 9>&-: postprocess leaves a background job running for ~2-3 s (SDDM sync,
# unlock blur). If it inherited fd 9 it would keep holding theme.lock, and the
# next wallpaper change would wait for the greeter's blur before recolouring.
"$HOME/.local/bin/wal-postprocess.sh" 9>&-
