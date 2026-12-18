# my-dotfiles

Arch Linux desktop built on Hyprland, with one visual language across every surface:
translucent "glass" panels blurred by the compositor, and a single accent colour taken
from the current wallpaper.

The bar, the launcher, the notification centre, Mission Control overview, the
Wi-Fi/Bluetooth/power/calendar/level panels, the lock screen, and native GTK3/GTK4/Qt5/Qt6
apps all read the same generated design tokens, so changing the wallpaper re-themes
the whole desktop at once.

## Screenshots

![Desktop](screenshots/desktop.webp)
![Launcher](screenshots/launcher.webp)
![Wallpaper picker](screenshots/wallpapers.webp)
![Bluetooth panel](screenshots/bluetooth.webp)

## Components

| Role | Tool | Config |
|---|---|---|
| Compositor | Hyprland 0.57+ (Lua config) | `.config/hypr/` |
| Lock / idle | hyprlock, hypridle | `.config/hypr/hyprlock.conf`, `hypridle.conf` |
| Bar | Waybar | `.config/waybar/` |
| Launcher and menus | rofi | `.config/rofi/` |
| Overview, calendar, volume/brightness, Wi-Fi, Bluetooth, power | Quickshell | `.config/quickshell/` |
| Notifications | swaync | `.config/swaync/` |
| Native toolkits | GTK3, GTK4/libadwaita, Qt5/Qt6 (`qt5ct`/`qt6ct`) | `.config/gtk-{3,4}.0/`, `.config/qt{5,6}ct/` |
| Wallpaper | awww + `unlock-reveal.sh` | `.local/bin/wallpaper-apply.sh` |
| Colour scheme | pywal + `gen-glass-theme.py` | `.config/wal/templates/`, `.local/bin/` |
| Touchpad gestures | libinput-gestures | `.config/libinput-gestures.conf` |
| Terminal | kitty | `.config/kitty/` |
| Shell | fish, starship, fastfetch | `.config/fish/`, `.config/starship.toml`, `.config/fastfetch/` |

## Repository layout

```
.
├── .config/
│   ├── hypr/            Hyprland Lua modules, hyprlock, hypridle
│   ├── waybar/          bar layout, style, caffeine and refresh-rate scripts
│   ├── rofi/            Spotlight-style launcher, wallpaper grid, compact menu
│   ├── quickshell/      Mission Control overview, calendar, level, Wi-Fi, Bluetooth, power panels
│   ├── swaync/          notification centre layout and style
│   ├── gtk-3.0/         GTK3 defaults (stylesheet exported from wal/templates/gtk3.css)
│   ├── gtk-4.0/         GTK4 / libadwaita glass layout and defaults
│   ├── qt5ct/  qt6ct/   Qt5/Qt6 appearance configs (palettes and QSS generated)
│   ├── wal/templates/   pywal templates for Hyprland, GTK3 and rofi
│   ├── scripts/         screenshots, night light, caffeine, idle dimming, battery, Wi-Fi autoswitch, dictionary
│   ├── systemd/user/    hyprland-session.target
│   ├── kitty/  fish/  fastfetch/
│   ├── starship.toml
│   └── libinput-gestures.conf
├── .local/
│   ├── bin/             wallpaper pipeline, theme generator, unlock reveal, refresh-rate toggle
│   └── share/fonts/     Phosphor Regular icon font (MIT)
├── screenshots/
├── install.sh
└── packages.txt
```

## Installation

The configs target Arch Linux. Hyprland must be **0.56 or newer** (tested on 0.57+): the
config is written in Lua and older releases only read `hyprland.conf`.

```bash
git clone https://github.com/designer-savage/my-dotfiles.git
cd my-dotfiles
grep -v '^#' packages.txt | paru -S --needed -
./install.sh
```

`install.sh` symlinks everything into `~/.config`, `~/.local/bin` and `~/.local/share/fonts`,
and renders `qt5ct.conf` / `qt6ct.conf` with your actual `$HOME` path. Anything already in
place is moved aside with a `.backup.<timestamp>` suffix; nothing is deleted.

After that:

1. Put a few images into `~/wallpapers`.
2. Add yourself to the `input` group and enable the gesture daemon:
   `sudo gpasswd -a $USER input`, then `systemctl --user enable --now libinput-gestures`.
3. Log into Hyprland and pick a wallpaper with `Super+W`. Until the first wallpaper
   is applied the generated colour files do not exist yet, so the bar, panels and
   GTK/Qt surfaces start unstyled.
4. Optionally put a square avatar at `~/.face` for the lock screen.

The lock screen clock uses `OPPO Big Clock Wide`, a proprietary ColorOS font that is
not redistributed here. Without it hyprlock falls back to the default font; change
`font_family` on the clock label in `hypr/hyprlock.conf` to whatever you prefer.

### Adapting it to another machine

A few values are specific to the laptop this was built on:

- **Monitor:** `hypr/monitor.lua` sets `eDP-1` to 2560x1600 at 120 Hz.
  `hypr-monitor-hz.sh` and `waybar/scripts/hz.sh` assume the same output.
- **Keyboard device:** layout switching calls
  `hyprctl switchxkblayout at-translated-set-2-keyboard`. Find yours with
  `hyprctl devices` and replace it in `hypr/binds.lua` and `waybar/config.jsonc`.
- **Applications:** `Super+B`, `Super+O` and `Super+T` launch Chrome, Obsidian and Telegram.
- **Wi-Fi autoswitch:** `scripts/wifi-autoswitch.py` monitors connection quality (latency,
  loss, jitter, small-transfer speed) and only switches on sustained degradation with an
  automatic 150 s rollback guard. Set `WIFI_AUTOSWITCH_HOTSPOT` if you want it to prefer
  a phone hotspot when available.

## How theming works

Applying a wallpaper (`Super+W`, `Super+Shift+W`, or `wallpaper-apply.sh <image>`) runs
one pipeline:

1. `awww` crossfades to the new image (0.6 s at 120 fps), serialised by two `flock`
   locks so rapid wallpaper presses stay in order.
2. `wal -i ... -n -q -e` regenerates the palette in `~/.cache/wal/` and renders templates.
3. `wal-postprocess.sh` runs `gen-glass-theme.py`, reloads swaync's CSS, copies the
   GTK3 stylesheet, and refreshes `~/.cache/wal/unlock-blur.jpg` in the background.
   Waybar repaints in place via `reload_style_on_change: true`.
4. `gen-glass-theme.py` writes the shared design tokens for every surface:
   - `rofi/glass.rasi`, `waybar/glass.css`, `swaync/glass.css`
   - `gtk-3.0/glass.css`, `gtk-4.0/glass.css`
   - `qt5ct/glass.{conf,qss}`, `qt6ct/glass.{conf,qss}` (atomic writes trigger qtct live reload)
   - `~/.cache/wal/glass.json` (Quickshell) and `~/.cache/wal/glass-hyprlock.conf` (hyprlock)

The accent is sampled from the **image**, not from pywal's palette, and cached per file
in `~/.cache/wal/glass-accent-cache.json`. Each quantised colour is scored by
`sqrt(area) * chroma * lightness_weight` so near-black and near-white never win, hue is
never fabricated, and saturation/lightness are only nudged as far as needed to stay
legible on dark glass.

The panels themselves stay neutral. rofi, Waybar, swaync and Quickshell paint a
translucent fill; Hyprland supplies the blur via layer rules in `hypr/layerrules.lua`.

## Hyprland notes

The config is split into modules that `hyprland.lua` loads with `require()`:
`monitor`, `autostart`, `decoration`, `animations`, `input`, `binds`, `windowrules`
and `layerrules`.

- **IPC syntax.** With a Lua config, legacy forms such as
  `hyprctl dispatch workspace 2` or `hyprctl keyword …` are rejected. Use
  `hyprctl dispatch 'hl.dsp.focus({ workspace = 2 })'` and `hyprctl eval '…'`.
- **Native Waybar modules.** Waybar uses `hyprland/workspaces` and `hyprland/language`
  directly, with Phosphor icons across status modules. Clicking clock, volume, backlight,
  network, Bluetooth or power opens the matching Quickshell glass popup.
- **Mission Control overview.** `Super+Tab` or a three-finger swipe up opens
  `quickshell/components/Overview.qml` showing all workspaces and windows, with
  keyboard navigation, drag-and-drop between workspaces and `Super+Q` to close the
  selected window. Window cycling lives on `Alt+Tab`.
- **Animations & popups.** Windows, layers and Wayland popups share paired `popin 90%`
  (250 ms) animations with inverse `easeOutCubic`/`easeInCubic` curves. XWayland menus
  from Chromium/Electron have dedicated rules in `windowrules.lua` to avoid double shadows
  and blur halos.
- **Session reveal.** At login, `unlock-reveal.sh` fades black → blurred wallpaper →
  sharp wallpaper and then starts Waybar, Quickshell and swaync so bars never flash over
  a blank screen. An independent watchdog in `autostart.lua` guarantees recovery.
- **Refresh rate.** 120 Hz is the baseline on battery and AC alike. `Super+H` (or the
  Hz module in Waybar) toggles 60 Hz manually; the override survives `hyprctl reload`.
- **Touchpad scrolling.** Global `scroll_factor = 0.1` in `input.lua` with per-class
  override for `kitty` in `windowrules.lua` normalises scroll distance across toolkits.
- **Idle.** Half-brightness dim (`scripts/idle-brightness.sh`) after 5 minutes, screen
  off after 10, lock after 29. `Super+I` (or the caffeine icon in Waybar) inhibits idle
  via a transient user systemd unit tied to `hyprland-session.target`.

## Key bindings

`Super` is the Windows key. The full list is in `.config/hypr/binds.lua`.

**Applications**

| Keys | Action |
|---|---|
| `Super+Return` | Terminal |
| `Super+Shift+Return` | Floating terminal |
| `Super+R` | Launcher |
| `Super+E` | File manager |
| `Super+B` | Browser |
| `Super+O` | Obsidian |
| `Super+T` | Telegram |
| `Super+L` | Lock screen |
| `Menu` | Look up the selected word in a dictionary |

**Windows**

| Keys | Action |
|---|---|
| `Super+Q` | Close active window (or selected window in Mission Control) |
| `Super+F` | Fullscreen |
| `Super+C` | Toggle floating |
| `Super+Shift+C` | Pin a window on every workspace, picture-in-picture style |
| `Super+P` / `Super+J` | Pseudo-tile / toggle split |
| `Super+Arrows` | Move focus |
| `Super+Shift+Arrows` | Move window |
| `Super+Ctrl+Arrows` | Resize window |
| `Super+Tab` | Mission Control overview |
| `Alt+Tab` / `Alt+Shift+Tab` | Cycle windows |
| `Super+drag` / `Alt+drag` | Move / resize with the mouse |

**Workspaces**

| Keys | Action |
|---|---|
| `Super+1`…`Super+0` | Switch to workspace 1–10 |
| `Super+Shift+1`…`0` | Move window to workspace 1–10 |
| `Super+S` / `Super+Shift+S` | Toggle / send to the scratch workspace |
| `Super+Scroll` | Next / previous workspace |
| Three-finger swipe left / right | Next / previous workspace |
| Three-finger swipe up / down | Open / close Mission Control overview |

**System**

| Keys | Action |
|---|---|
| `Super+W` | Wallpaper picker |
| `Super+Shift+W` | Random wallpaper |
| `Super+N` | Night light |
| `Super+I` | Keep the screen awake (caffeine) |
| `Super+H` | Toggle 120 / 60 Hz |
| `Super+Space` | Switch keyboard layout |
| `Super+Shift+N` | Clear notifications |
| `Print` / `Shift+Print` | Screenshot of an area / the whole screen |
| `Super+Shift+R` | Stop gpu-screen-recorder |
