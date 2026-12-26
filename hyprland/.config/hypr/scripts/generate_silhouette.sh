#!/bin/bash
# Generate/link a silhouette from a wallpaper for hyprlock backup,
# reusing the shared SHA-256 foreground cache from extractFg.sh.

WALLPAPER="$1"
OUTPUT="$HOME/.cache/silhouette.png"
NANDOROID_CACHE="$HOME/.cache/nandoroid"
EXTRACT_SCRIPT="$HOME/dotfiles/modified_repos/nandoroid-shell/scripts/extractFg.sh"

# Do NOT delete the existing silhouette when called without a valid wallpaper file
# (e.g. during matugen color hex runs).
if [ -z "$WALLPAPER" ] || [ ! -f "$WALLPAPER" ]; then
    exit 0
fi

SRCHASH=$(sha256sum "$WALLPAPER" | awk '{print substr($1, 1, 10)}')
CACHED="$NANDOROID_CACHE/foregrounds/${SRCHASH}.png"

if [ -s "$CACHED" ]; then
    touch "$CACHED" 2>/dev/null || true
    ln -sf "$CACHED" "$OUTPUT"
    exit 0
fi

if [ -x "$EXTRACT_SCRIPT" ]; then
    if "$EXTRACT_SCRIPT" "$WALLPAPER" "$NANDOROID_CACHE" >/dev/null 2>&1 && [ -s "$CACHED" ]; then
        ln -sf "$CACHED" "$OUTPUT"
        exit 0
    fi
fi

# Fallback if extractFg.sh is unavailable
if ! command -v rembg &> /dev/null; then
    echo "rembg is not installed. Silhouette generation skipped."
    exit 0
fi

mkdir -p "$NANDOROID_CACHE/foregrounds"
TMP="$CACHED.tmp.$$"
if rembg i "$WALLPAPER" "$TMP" && [ -s "$TMP" ]; then
    mv -f "$TMP" "$CACHED"
    ln -sf "$CACHED" "$OUTPUT"
else
    rm -f "$TMP"
fi
