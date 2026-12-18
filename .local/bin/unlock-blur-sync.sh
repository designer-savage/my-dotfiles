#!/bin/bash
# unlock-blur-sync.sh
#
# Builds ~/.cache/wal/unlock-blur.jpg: the LAST frame the glass-login greeter
# shows before its exit veil, so unlock-reveal.sh can fade black -> this ->
# sharp wallpaper after login and the eye reads one continuous picture
# (faceid/DESIGN.md §6.1, §6.4).
#
# The greeter draws /var/lib/glass-login/background.jpg (blurred wallpaper,
# 2560x1600) and puts a black rectangle of `dimOpacity` over it (Main.qml
# "backdrop"). Here that rectangle is baked in: black alpha-blend in sRGB,
# which is what `-fill black -colorize N` does and what Qt Quick does. So the
# result is pixel for pixel the greeter's frame (± one JPEG generation).
#
# Run from wal-postprocess.sh AFTER sddm-theme-sync.sh (which writes
# background.jpg); also safe to run by hand. If background.jpg is missing or
# belongs to another wallpaper, the same blur recipe as sddm-theme-sync.sh is
# rendered from the wallpaper instead. If nothing can be built the old file is
# removed: unlock-reveal.sh then degrades to a plain fade from black, which is
# better than fading through the previous wallpaper's blur.
#
# Atomic (temp + rename), serialised with flock, never fails hard.

OUT="$HOME/.cache/wal/unlock-blur.jpg"
ASSETS="/var/lib/glass-login"
BG="$ASSETS/background.jpg"
STAMP="$ASSETS/.sync-stamp"
WALL="$HOME/wallpapers/current"
BGFLAT="#0E0F12"   # same flatten colour as sddm-theme-sync.sh
W=2560
H=1600

log() { echo "unlock-blur-sync: $*" >&2; }

command -v magick >/dev/null || { log "no magick, leaving things as they are"; exit 0; }
mkdir -p "$(dirname "$OUT")"

# (the 2>/dev/null belongs to the group: on a bare `exec` it would silence
# this whole script's stderr)
{ exec 9>"$(dirname "$OUT")/.unlock-blur.lock"; } 2>/dev/null && { flock -w 30 9 || { log "lock busy for 30 s, giving up"; exit 0; }; }

# ─── dim: whatever the installed theme says ────────────────────────────────
DIM=""
for conf in /usr/share/sddm/themes/glass-login/theme.conf \
            "$HOME/.config/sddm/themes/glass-login/theme.conf"; do
    v=$(grep -m1 '^dimOpacity=' "$conf" 2>/dev/null | cut -d= -f2- | tr -d ' "')
    if [[ $v =~ ^(0(\.[0-9]+)?|1(\.0+)?)$ ]]; then DIM=$v; break; fi
done
[ -n "$DIM" ] || DIM=0.55
PCT=$(awk -v d="$DIM" 'BEGIN { printf "%.2f", d * 100 }')

# ─── is the greeter's background.jpg built from the current wallpaper? ─────
real=$(readlink -f "$WALL" 2>/dev/null)
fresh=0
if [ -n "$real" ] && [ -f "$BG" ] && [ -f "$STAMP" ]; then
    sig=$(stat -L -c '%n:%s:%Y' "$real" 2>/dev/null)
    stamped=$(grep -m1 '^wall=' "$STAMP" | cut -d= -f2-)
    [[ -n $sig && $stamped == "$sig":* ]] && fresh=1
fi

tmp="$(dirname "$OUT")/.unlock-blur.tmp.$$.jpg"
ok=0
if [ $fresh = 1 ]; then
    magick "$BG" -colorspace sRGB -fill black -colorize "$PCT" \
        -quality 95 -sampling-factor 4:4:4 "JPG:$tmp" 2>/dev/null && ok=1
elif [ -n "$real" ] && [ -e "$real" ]; then
    log "greeter background missing or stale, rendering from $real"
    # Same recipe as sddm-theme-sync.sh (fed on stdin: a [ ] in the name would
    # be read as a frame selector), then the dim.
    magick "-[0]" -colorspace sRGB -background "$BGFLAT" -alpha remove -alpha off \
        -resize "${W}x${H}^" -gravity center -extent "${W}x${H}" \
        -resize 25% -blur 0x10 -resize "${W}x${H}!" \
        +level 5%,95% -modulate 100,125 \
        -attenuate 0.25 +noise Gaussian \
        -fill black -colorize "$PCT" \
        -quality 95 -sampling-factor 4:4:4 "JPG:$tmp" < "$real" 2>/dev/null && ok=1
else
    log "no wallpaper at $WALL"
fi

if [ $ok = 1 ] && [ -s "$tmp" ]; then
    mv -f "$tmp" "$OUT"
else
    rm -f "$tmp" "$OUT"
    log "could not build $OUT, reveal will fade straight from black to the wallpaper"
fi
exit 0
