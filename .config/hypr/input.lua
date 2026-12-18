hl.config({
    input = {
        kb_layout = "us,ru",
        kb_options = "grp:toggle",
        follow_mouse = 1,
        touchpad = {
            natural_scroll = true,
            scroll_factor = 0.1,
        },
    },

})

-- Three-finger workspace swipes are handled by libinput-gestures.
-- It dispatches one fixed workspace step per completed swipe, unlike
-- Hyprland's interactive workspace gesture, which reacts to swipe velocity.
