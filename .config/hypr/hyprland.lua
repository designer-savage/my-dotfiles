-- Hyprland 0.56+ entry point. Each required module owns one configuration area.

require("monitor")
require("autostart")
require("decoration")
require("animations")
require("input")
require("binds")
require("windowrules")
require("layerrules")

hl.env("XCURSOR_SIZE", "42")
hl.env("HYPRCURSOR_SIZE", "42")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
hl.env("GDK_BACKEND", "wayland,x11")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct", true)

hl.config({
    xwayland = {
        force_zero_scaling = true,
    },

    general = {
        extend_border_grab_area = 10,
    },

    -- Unlock handoff (faceid/DESIGN.md §6.3): between the greeter's last frame
    -- and the first wallpaper frame Hyprland must show plain black, not the
    -- default #111111 with a random logo. unlock-reveal.sh then fades black ->
    -- blurred wallpaper -> sharp wallpaper on top of this.
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        force_default_wallpaper = 0,
        background_color = "rgb(000000)",
    },
})
