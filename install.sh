#!/bin/bash

# Dotfiles installation script.
# Symlinks configs, scripts and fonts from the repo into ~/.config and ~/.local.
# Existing files are backed up with a timestamp suffix.

set -e

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.config"
BIN_DIR="$HOME/.local/bin"
FONT_DIR="$HOME/.local/share/fonts"
STAMP="$(date +%Y%m%d_%H%M%S)"

echo "==> Installing configs from $DOTFILES_DIR"

backup_if_exists() {
    local target=$1
    if [ -e "$target" ] || [ -L "$target" ]; then
        echo "Backup:  $target -> $target.backup.$STAMP"
        mv "$target" "$target.backup.$STAMP"
    fi
}

create_symlink() {
    local source=$1
    local target=$2
    backup_if_exists "$target"
    echo "Symlink: $target -> $source"
    ln -s "$source" "$target"
}

install_templated() {
    local source=$1
    local target=$2
    backup_if_exists "$target"
    echo "Render:  $target (from $source)"
    sed "s|__HOME__|$HOME|g" "$source" > "$target"
}

mkdir -p "$CONFIG_DIR" "$BIN_DIR" "$FONT_DIR" \
         "$CONFIG_DIR/wal" "$CONFIG_DIR/fish" \
         "$CONFIG_DIR/gtk-3.0" "$CONFIG_DIR/gtk-4.0" \
         "$CONFIG_DIR/qt5ct" "$CONFIG_DIR/qt6ct" \
         "$CONFIG_DIR/systemd/user"

# --- ~/.config directories ---
for dir in hypr waybar rofi quickshell swaync kitty scripts fastfetch; do
    create_symlink "$DOTFILES_DIR/.config/$dir" "$CONFIG_DIR/$dir"
done

# --- single files and partial directories ---
# wal, fish, gtk and systemd also hold machine-local state (cache, bookmarks,
# fish_variables, generated stylesheets, user units), so only the tracked parts
# are linked, not the whole directory.
create_symlink "$DOTFILES_DIR/.config/wal/templates" "$CONFIG_DIR/wal/templates"
for file in config.fish fish_plugins; do
    create_symlink "$DOTFILES_DIR/.config/fish/$file" "$CONFIG_DIR/fish/$file"
done
create_symlink "$DOTFILES_DIR/.config/gtk-3.0/settings.ini" "$CONFIG_DIR/gtk-3.0/settings.ini"
for file in settings.ini gtk.css; do
    create_symlink "$DOTFILES_DIR/.config/gtk-4.0/$file" "$CONFIG_DIR/gtk-4.0/$file"
done
create_symlink "$DOTFILES_DIR/.config/systemd/user/hyprland-session.target" \
               "$CONFIG_DIR/systemd/user/hyprland-session.target"
for file in starship.toml libinput-gestures.conf; do
    create_symlink "$DOTFILES_DIR/.config/$file" "$CONFIG_DIR/$file"
done

# --- Qt5 / Qt6 configs (qtct requires absolute paths, not $HOME or ~) ---
install_templated "$DOTFILES_DIR/.config/qt5ct/qt5ct.conf" "$CONFIG_DIR/qt5ct/qt5ct.conf"
install_templated "$DOTFILES_DIR/.config/qt6ct/qt6ct.conf" "$CONFIG_DIR/qt6ct/qt6ct.conf"

# --- ~/.local/bin helpers ---
for script in "$DOTFILES_DIR"/.local/bin/*; do
    create_symlink "$script" "$BIN_DIR/$(basename "$script")"
done

# --- ~/.local/share/fonts (Phosphor icon font) ---
if [ -d "$DOTFILES_DIR/.local/share/fonts/Phosphor" ]; then
    create_symlink "$DOTFILES_DIR/.local/share/fonts/Phosphor" "$FONT_DIR/Phosphor"
    command -v fc-cache >/dev/null 2>&1 && fc-cache -f "$FONT_DIR" >/dev/null 2>&1 || true
fi

echo ""
echo "==> Done."
echo ""
echo "Next steps:"
echo "  1. Install packages:  grep -v '^#' packages.txt | paru -S --needed -"
echo "  2. Put some images into ~/wallpapers"
echo "  3. Log into Hyprland and pick a wallpaper with Super+W."
echo "     That generates the colour scheme every panel and GTK/Qt app imports."
