#!/usr/bin/env bash
# Wallpaper picker (SUPER+W)
#
# Renders ~/wallpapers as a thumbnail grid in rofi and applies the pick.
#
# Two things matter for how it looks:
#   * thumbnails are cropped to the screen's own 16:10 ratio and rendered at
#     exactly the size the theme draws (see THUMB_W/H), so rofi shows them 1:1;
#   * the visible label is the file name cleaned up (no extension, no
#     separators, title-cased) — selection travels back by row index, so the
#     pretty label never has to round-trip to a path.
#
# And one for how fast it opens: with a warm cache nothing below forks a
# process per wallpaper. md5sum/sed/readlink/grep once per file used to add
# ~1.5 s before rofi even started.

set -uo pipefail

WALL_DIR="$HOME/wallpapers"
THUMB_DIR="$HOME/.cache/wallpaper-thumbs"
THEME="$HOME/.config/rofi/themes/wallpapers.rasi"
# Exactly the tile the theme draws: element-icon is 335px wide, 16:10 → 209.
# rofi decodes at the icon box size and then scales to `size`, so anything
# bigger is thrown away by a bilinear resample and anything smaller is
# stretched. A Lanczos thumbnail at the final size is the sharpest option and
# also the cheapest to decode.
THUMB_W=335
THUMB_H=209
THUMB_R=11   # = the radius the theme used to put on element-icon
JOBS=8

mkdir -p "$THUMB_DIR"

mapfile -d '' -t files < <(
    find "$WALL_DIR" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
           -o -iname '*.gif' -o -iname '*.webp' \) \
        ! -name '.*' -print0 | sort -z
)

if [ ${#files[@]} -eq 0 ]; then
    notify-send "Wallpapers" "No images in $WALL_DIR"
    exit 0
fi

# The rounded corners are baked into the thumbnail (PNG alpha) rather than
# left to element-icon's border-radius: the icon box is a 335px square (see the
# theme), so a radius there rounds the box, and the image's bottom corners,
# which sit 126px above the box's bottom, came out square.
make_thumb() {
    local src="$1" dst="$2" tmp="$2.tmp.png" ok=1
    if command -v vipsthumbnail &>/dev/null; then
        vipsthumbnail "$src" --size "${THUMB_W}x${THUMB_H}" --smartcrop attention \
            -o "$tmp[strip]" 2>/dev/null && ok=0
    fi
    if [ $ok -ne 0 ]; then
        magick "$src[0]" -thumbnail "${THUMB_W}x${THUMB_H}^" -gravity center \
            -extent "${THUMB_W}x${THUMB_H}" -strip "$tmp" 2>/dev/null || return 1
    fi
    magick "$tmp" -alpha set \
        \( +clone -alpha extract -fill black -colorize 100 -fill white \
           -draw "roundrectangle 0,0,$((THUMB_W - 1)),$((THUMB_H - 1)),$THUMB_R,$THUMB_R" \) \
        -alpha off -compose CopyOpacity -composite "$dst" 2>/dev/null ||
        mv -f "$tmp" "$dst"
    rm -f "$tmp"
}
export -f make_thumb
export THUMB_W THUMB_H THUMB_R

# The cache key is the file name plus the geometry and radius, so changing THUMB_W/H
# rebuilds cleanly, and `-nt` re-renders a wallpaper replaced under the same
# name. Both are bash builtins: no md5sum per file.
todo=()
thumbs=()
declare -A wanted=()
for f in "${files[@]}"; do
    t="$THUMB_DIR/${f##*/}.${THUMB_W}x${THUMB_H}r${THUMB_R}.png"
    thumbs+=("$t")
    wanted[$t]=1
    [ "$f" -nt "$t" ] && todo+=("$f" "$t")
done

# A cold cache over ~80 wallpapers is a visible stall before rofi appears,
# so the missing ones render in parallel.
if [ ${#todo[@]} -gt 0 ]; then
    printf '%s\0' "${todo[@]}" |
        xargs -0 -n2 -P "$JOBS" bash -c 'make_thumb "$0" "$1"' 2>/dev/null
fi

# Drop thumbnails that no longer belong to anything: wallpapers that were
# deleted, and tiles left behind by an earlier THUMB_W/H or naming scheme.
stale=()
shopt -s nullglob
for t in "$THUMB_DIR"/*.jpg "$THUMB_DIR"/*.png; do
    [ -n "${wanted[$t]-}" ] || stale+=("$t")
done
shopt -u nullglob
[ ${#stale[@]} -gt 0 ] && rm -f -- "${stale[@]}"

# "anime_girl_plus_rockets.png" → "Anime Girl Plus Rockets", into $label.
# Sets a variable instead of printing so the caller needs no $( ) subshell.
pretty() {
    local n="${1%.*}" w
    local -a words
    read -ra words <<< "${n//[_-]/ }"
    label=""
    for w in "${words[@]}"; do label+="${label:+ }${w^}"; done
}

# Open the grid on the wallpaper that is currently applied, the way macOS
# shows the active one already selected.
current=$(readlink -f "$WALL_DIR/current" 2>/dev/null || true)
selected_row=0

entries=""
for i in "${!files[@]}"; do
    [ "${files[$i]}" = "$current" ] && selected_row=$i
    pretty "${files[$i]##*/}"
    icon="${thumbs[$i]}"
    [ -f "$icon" ] || icon="${files[$i]}"
    entries+="${label}\x00icon\x1f${icon}\n"
done

# -format i returns the row's index in the input list, so the displayed label
# stays free-form and never has to be mapped back onto a file name.
index=$(printf "%b" "$entries" | rofi -dmenu -i -format i -p "" -show-icons \
    -selected-row "$selected_row" -theme "$THEME")

[[ "$index" =~ ^[0-9]+$ ]] || exit 0
[ "$index" -lt "${#files[@]}" ] || exit 0

"$HOME/.local/bin/wallpaper-apply.sh" "${files[$index]}"
