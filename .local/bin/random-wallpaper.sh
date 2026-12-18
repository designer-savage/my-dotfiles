#!/bin/bash
# Random wallpaper (SUPER+SHIFT+W). Never picks the one already on screen,
# which used to make the key look like it did nothing.
WALL_DIR="$HOME/wallpapers"
current=$(readlink -f "$WALL_DIR/current" 2>/dev/null)

selected=$(find "$WALL_DIR" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.gif' \
       -o -iname '*.png' -o -iname '*.webp' \) \
    ! -name ".*" | grep -vxF -- "${current:-/nonexistent}" | shuf -n1)

[ -f "$selected" ] && exec ~/.local/bin/wallpaper-apply.sh "$selected"
