#!/usr/bin/env bash
# Keep the existing Hyprland autostart entry; the controller holds a singleton lock.
exec python3 "$HOME/.config/scripts/wifi-autoswitch.py" "$@"
