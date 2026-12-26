#!/usr/bin/env bash
# Generate/link a silhouette from a wallpaper for hyprlock backup,
# reusing the shared SHA-256 foreground cache from extractFg.sh.
# Includes a 3s debounce + latest-wins guard so rapid wallpaper switching
# never launches unnecessary rembg neural network runs.

WALLPAPER="${1:-}"
OUTPUT="$HOME/.cache/silhouette.png"
NANDOROID_CACHE="$HOME/.cache/nandoroid"
DSTDIR="$NANDOROID_CACHE/foregrounds"
LATEST_REQ_FILE="$DSTDIR/latest_request.txt"
WP_STATE_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/wallpaper/path.txt"
EXTRACT_SCRIPT="$HOME/dotfiles/modified_repos/nandoroid-shell/scripts/extractFg.sh"

# Do NOT delete the existing silhouette when called without a valid wallpaper file
# (e.g. during matugen color hex runs).
if [ -z "$WALLPAPER" ] || [ ! -f "$WALLPAPER" ]; then
    exit 0
fi

REAL_WP="$(realpath "$WALLPAPER" 2>/dev/null || printf '%s' "$WALLPAPER")"
SRCHASH=$(sha256sum "$REAL_WP" | awk '{print substr($1, 1, 10)}')
CACHED="$DSTDIR/${SRCHASH}.png"

mkdir -p "$DSTDIR"

# Fast-path: cache hit links immediately with zero delay
if [ -s "$CACHED" ]; then
    touch "$CACHED" 2>/dev/null || true
    ln -sf "$CACHED" "$OUTPUT"
    exit 0
fi

# Record this wallpaper as the latest request and debounce 3 seconds
printf '%s\n' "$REAL_WP" > "${LATEST_REQ_FILE}.tmp.$$" && mv -f "${LATEST_REQ_FILE}.tmp.$$" "$LATEST_REQ_FILE"
sleep 3

# Abort silently if a newer wallpaper was requested during the debounce window
LATEST_WP=""
[ -f "$LATEST_REQ_FILE" ] && read -r LATEST_WP < "$LATEST_REQ_FILE"
if [ "$LATEST_WP" != "$REAL_WP" ]; then
    exit 0
fi

# Also abort if matugen's active wallpaper path already moved on
if [ -s "$WP_STATE_FILE" ]; then
    STATE_WP=""
    read -r STATE_WP < "$WP_STATE_FILE"
    if [ -n "$STATE_WP" ] && [ -f "$STATE_WP" ]; then
        REAL_STATE="$(realpath "$STATE_WP" 2>/dev/null || printf '%s' "$STATE_WP")"
        if [ "$REAL_STATE" != "$REAL_WP" ]; then
            exit 0
        fi
    fi
fi

# Re-check cache after debounce
if [ -s "$CACHED" ]; then
    touch "$CACHED" 2>/dev/null || true
    ln -sf "$CACHED" "$OUTPUT"
    exit 0
fi

# Run extractFg.sh (enforces global lock, latest-wins cancellation, and cgroup RAM/CPU caps)
if [ -x "$EXTRACT_SCRIPT" ]; then
    if "$EXTRACT_SCRIPT" "$REAL_WP" "$NANDOROID_CACHE" >/dev/null 2>&1 && [ -s "$CACHED" ]; then
        ln -sf "$CACHED" "$OUTPUT"
        exit 0
    fi
fi
exit 0
