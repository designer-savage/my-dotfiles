hl.window_rule({ match = { class = "Lorien" }, opacity = "0.8 1" })
hl.window_rule({ match = { class = "sublime_text" }, opacity = "0.88 1" })
hl.window_rule({ match = { class = "thunar" }, opacity = "0.9 1" })
hl.window_rule({ match = { class = "Thunar" }, opacity = "0.9 1" })
hl.window_rule({ match = { class = "org.pwmt.zathura" }, opacity = "0.9 1" })
hl.window_rule({ match = { class = "firefox" }, opacity = "1.0 1.0" })

-- Restore normal touchpad scrolling in kitty despite the global 0.1 factor.
hl.window_rule({ match = { class = "kitty|scratchterm" }, scroll_touchpad = 1.0 })

hl.window_rule({ match = { class = "mpv" }, float = true })
hl.window_rule({ match = { class = "mpv" }, size = { 640, 360 } })
hl.window_rule({ match = { class = "mpv" }, center = true })
hl.window_rule({ match = { class = "mpv" }, opacity = "1.0 1.0" })

hl.window_rule({ match = { float = true }, center = true })

-- GTK file chooser that Chrome, Electron and other portal clients open.
-- It used to tile into the layout like a normal window. No size rule: GTK
-- restores its own (org.gtk.Settings.FileChooser window-size) and wins.
hl.window_rule({ match = { class = "xdg-desktop-portal-gtk" }, float = true })
hl.window_rule({ match = { class = "xdg-desktop-portal-gtk" }, center = true })

hl.window_rule({ match = { class = "scratchterm" }, float = true })
hl.window_rule({ match = { class = "scratchterm" }, size = { "85%", "70%" } })
hl.window_rule({ match = { class = "scratchterm" }, center = true })

-- Chromium/Electron XWayland menus have empty class/title and include their
-- own transparent shadow padding. Blurring/decorating that padding makes a halo.
hl.window_rule({
    match = { class = "^$", title = "^$", xwayland = true, float = true },
    no_blur = true,
    no_shadow = true,
    border_size = 0,
    rounding = 0,
})
