#!/bin/bash
# unlock-reveal.sh: the Hyprland half of the unlock handoff (greeter -> desktop).
# Spec: ~/.config/faceid/DESIGN.md §6. Replaces restore-wallpaper.sh in
# autostart.lua (that script stays in place as a plain "set the wallpaper").
#
# The greeter cuts to black on success; Hyprland's first frame is black too
# (misc:background_color, no logo). This script then draws, on top of the
# `awww-daemon --no-cache` that autostart started first:
#
#   t0     daemon answers          black -> unlock-blur.jpg   fade 0.24 s
#   t0+.36 (0.24 fade + 0.12 rest) blur  -> sharp wallpaper   fade 0.60 s
#   +0.2 s after that              waybar, quickshell, swaync start
#
# unlock-blur.jpg is the greeter's last frame (blurred wallpaper + the
# greeter's dim), built by unlock-blur-sync.sh from wal-postprocess.sh.
#
# The desktop must never end up without wallpaper, bar or notifications, so:
#   - an EXIT trap starts the bars however this script ends (error, signal),
#     and applies the wallpaper if we stopped between the two stages;
#   - waiting for the daemon is capped at 3 s; after that the wallpaper is set
#     without animation (-t none) and the bars start anyway;
#   - no unlock-blur.jpg: straight to the sharp wallpaper, fade 0.6 s from black;
#   - bars already running are never started a second time, so running this
#     by hand on a live desktop only replays the wallpaper fade;
#   - autostart.lua has an independent 5 s watchdog for the case that this
#     script does not run at all (missing, not executable, killed with -9).
#
# `wal -R -n` runs in parallel (autostart). The wallpaper stages do not depend
# on it: they read ~/.cache/wal/wal, which `wal -R` does not rewrite. The bars
# do read the palette files it re-exports, so they wait for it (cap 1.5 s).
#
# Timings of the last run: ~/.cache/unlock-reveal.log

BLUR="$HOME/.cache/wal/unlock-blur.jpg"
WALL_FILE="$HOME/.cache/wal/wal"
LOG="$HOME/.cache/unlock-reveal.log"

BEZIER="0.25,0.75,0.25,1"          # the theme's easeOut
FPS=120                             # awww default is 30: stair-steps on 120 Hz
FADE_BLUR=0.24                      # s
FADE_WALL=0.6                       # s
STAGE_GAP_US=360000                 # stage 1 issued -> stage 2 issued: 0.24 fade + 0.12 rest
BARS_DELAY_US=200000                # stage 2 issued -> bars start
DAEMON_CAP_US=3000000               # give up waiting for awww-daemon
DAEMON_RESPAWN_US=1000000           # no awww-daemon process by then: start one ourselves
WAL_CAP_US=1500000

# ─── time ──────────────────────────────────────────────────────────────────
# EPOCHREALTIME has the locale's radix character (a comma in ru_RU): strip it.
if [ -n "${EPOCHREALTIME:-}" ]; then
    now_us() { NOW=${EPOCHREALTIME/[.,]/}; }
else
    now_us() { NOW=$(date +%s%6N); }
fi
now_us; T0=$NOW

sleep_until() {                     # $1 = absolute time in µs
    now_us
    local d=$(( $1 - NOW )) s
    (( d > 0 )) || return 0
    printf -v s '%d.%06d' $(( d / 1000000 )) $(( d % 1000000 ))
    sleep "$s"
}

[ -f "$LOG" ] && mv -f "$LOG" "$LOG.prev"; : > "$LOG" 2>/dev/null
log() { now_us; printf '%6d ms  %s\n' $(( (NOW - T0) / 1000 )) "$*" >> "$LOG" 2>/dev/null; }

# ─── bars ──────────────────────────────────────────────────────────────────
bars_done=0
wait_wal() {                        # wal -R -n re-exports the palette files the bars read
    local end
    now_us; end=$(( NOW + WAL_CAP_US ))
    while pgrep -u "$UID" -f '/wal -R' >/dev/null 2>&1; do
        now_us; (( NOW >= end )) && { log "wal still running after 1.5 s, starting bars anyway"; return; }
        sleep 0.01
    done
}

start_bars() {
    (( bars_done )) && return
    bars_done=1
    wait_wal
    # setsid -f: detached, so they do not die with this script. Output is
    # inherited from autostart (the session journal), as when Hyprland ran them.
    if pgrep -u "$UID" -x waybar >/dev/null; then log "waybar already running"
    else setsid -f waybar && log "waybar started"; fi
    # The launcher asks Quickshell to enforce a single instance.
    if pgrep -u "$UID" -x quickshell >/dev/null; then log "quickshell already running"
    else setsid -f "$HOME/.local/bin/start-quickshell.sh" && log "start-quickshell.sh started"; fi
    if pgrep -u "$UID" -x swaync >/dev/null; then log "swaync already running"
    else setsid -f swaync && log "swaync started"; fi
}

# ─── wallpaper ─────────────────────────────────────────────────────────────
stage1_done=0
stage2_done=0
WALL=$(cat "$WALL_FILE" 2>/dev/null)
[ -f "$WALL" ] || WALL=$(readlink -f "$HOME/wallpapers/current" 2>/dev/null)
[ -f "$WALL" ] || WALL=""

fade() {                            # fade IMAGE SECONDS
    timeout 3 awww img "$1" -t fade --transition-duration "$2" \
        --transition-fps "$FPS" --transition-bezier "$BEZIER" >/dev/null 2>&1
}

finish() {
    trap - EXIT
    # Stopped between the stages: do not leave the dimmed blur on screen.
    if (( stage1_done && ! stage2_done )) && [ -n "$WALL" ]; then
        timeout 3 awww img "$WALL" -t none >/dev/null 2>&1
        log "cleanup: wallpaper applied without animation"
    fi
    start_bars
    log "done"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM

# awww-daemon is started by autostart.lua just before us. The socket check
# keeps the 10 ms poll honest: `awww query` against a missing socket retries
# internally for 0.5 s. A running daemon answers in ~5 ms.
RUNDIR="${XDG_RUNTIME_DIR:-/run/user/$UID}"
daemon_ready() {
    compgen -G "$RUNDIR/*awww-daemon*.sock" >/dev/null || return 1
    local out
    out=$(timeout 0.3 awww query 2>/dev/null) && [ -n "$out" ]
}

ready=0; respawned=0
end=$(( T0 + DAEMON_CAP_US ))
while :; do
    if daemon_ready; then ready=1; break; fi
    now_us
    (( NOW >= end )) && break
    if (( ! respawned && NOW - T0 >= DAEMON_RESPAWN_US )) && ! pgrep -u "$UID" -x awww-daemon >/dev/null; then
        respawned=1
        setsid -f awww-daemon --no-cache >/dev/null 2>&1
        log "no awww-daemon process after 1 s, started one"
    fi
    sleep 0.01
done

if (( ! ready )); then
    log "awww-daemon not ready after 3 s: degrading (no animation)"
    start_bars                      # bars first: they matter more than a last try at the wallpaper
    [ -n "$WALL" ] && timeout 3 awww img "$WALL" -t none >/dev/null 2>&1
    exit 0
fi
log "awww-daemon ready"

if [ -z "$WALL" ]; then
    log "no wallpaper known ($WALL_FILE, ~/wallpapers/current)"
    exit 0
fi

if [ -f "$BLUR" ]; then
    now_us; t1=$NOW
    if fade "$BLUR" "$FADE_BLUR"; then
        stage1_done=1
        log "stage 1: black -> unlock-blur.jpg"
        sleep_until $(( t1 + STAGE_GAP_US ))
    else
        log "stage 1 failed, going straight to the wallpaper"
    fi
else
    log "no unlock-blur.jpg, fading from black straight to the wallpaper"
fi

now_us; t2=$NOW
if fade "$WALL" "$FADE_WALL" || timeout 3 awww img "$WALL" -t none >/dev/null 2>&1; then
    log "stage 2: wallpaper"
else
    log "stage 2 failed"
fi
stage2_done=1                       # tried; the trap must not repeat it

sleep_until $(( t2 + BARS_DELAY_US ))
exit 0                              # trap: bars
