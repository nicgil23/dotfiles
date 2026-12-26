#!/usr/bin/env bash

# Helper script for Hyprland idle and lockscreen coordination

NANDOROID_DIR="$HOME/dotfiles/modified_repos/nandoroid-shell"
SAVED_DIM_FLAG="/tmp/hypr_dimmed"

is_screen_locked() {
    local locked
    locked=$(qs -p "$NANDOROID_DIR" ipc call lock isLocked 2>/dev/null | tr -d '[:space:]')
    if [ "$locked" = "true" ]; then
        return 0
    fi
    return 1
}

save_and_dim() {
    if [ ! -f "$SAVED_DIM_FLAG" ]; then
        brightnessctl -s >/dev/null 2>&1 && touch "$SAVED_DIM_FLAG"
    fi
    brightnessctl set 5% >/dev/null 2>&1
}

restore_brightness() {
    if [ -f "$SAVED_DIM_FLAG" ]; then
        brightnessctl -r >/dev/null 2>&1
        rm -f "$SAVED_DIM_FLAG"
    else
        local cur_pct
        cur_pct=$(brightnessctl -m 2>/dev/null | cut -d, -f4 | tr -d '%')
        if [ -n "$cur_pct" ] && [ "$cur_pct" -le 5 ]; then
            brightnessctl set 50% >/dev/null 2>&1
        fi
    fi
}

case "$1" in
    dim)
        save_and_dim
        ;;
    lockscreen-dim)
        if is_screen_locked; then
            save_and_dim
        fi
        ;;
    resume)
        if is_screen_locked; then
            exit 0
        fi
        restore_brightness
        ;;
    resume-force)
        restore_brightness
        ;;
    dpms-off)
        hyprctl dispatch dpms off
        ;;
    dpms-on)
        hyprctl dispatch dpms on
        restore_brightness
        ;;
    suspend)
        systemctl suspend
        ;;
    *)
        echo "Usage: $0 {dim|lockscreen-dim|resume|resume-force|dpms-off|dpms-on|suspend}"
        exit 1
        ;;
esac
