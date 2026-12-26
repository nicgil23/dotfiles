#!/usr/bin/env bash

QUERY="$1"
SCRIPT_DIR="$(dirname "$(realpath "$0")")"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nandoroid/wallpaper_picker"
SEARCH_DIR="$CACHE_DIR/search_thumbs"
MAP_FILE="$CACHE_DIR/search_map.txt"
DEAD_FILE="$CACHE_DIR/dead_urls.txt"
CONTROL_FILE="$CACHE_DIR/ddg_search_control"
LOG_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nandoroid/logs"
LOG_FILE="$LOG_DIR/ddg_downloader.log"
MAX_JOBS=4

mkdir -p "$LOG_DIR" "$CACHE_DIR" "$SEARCH_DIR"
touch "$MAP_FILE" "$DEAD_FILE"

# Prune dead URL cache older than 24 hours
if [ -f "$DEAD_FILE" ] && [ -n "$(find "$DEAD_FILE" -mmin +1440 2>/dev/null)" ]; then
    : > "$DEAD_FILE"
fi

echo "=== Starting search for: $QUERY ===" > "$LOG_FILE"

process_item() {
    local thumb_url="$1"
    local full_url="$2"

    local state
    state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
    if [[ "$state" == "stop" ]]; then
        exit 0
    fi
    while [[ "$state" == "pause" ]]; do
        sleep 1
        state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
    done

    if [ -z "$thumb_url" ] || [ -z "$full_url" ]; then return 0; fi

    local url_hash
    url_hash=$(printf '%s' "$full_url" | sha256sum | awk '{print substr($1, 1, 16)}')

    # Skip known-dead URLs
    if grep -qxF "$url_hash" "$DEAD_FILE" 2>/dev/null; then
        return 0
    fi

    local ext="${full_url##*.}"
    ext="${ext%%\?*}"
    ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
    if [[ ! "$ext" =~ ^(jpg|jpeg|png|webp|gif)$ ]]; then ext="jpg"; fi
    if [[ "$ext" == "webp" ]]; then ext="jpg"; fi

    local filename="ddg_${url_hash}.${ext}"
    local filepath="$SEARCH_DIR/$filename"
    local tmppath="${filepath}.tmp.$$"

    # Cache hit: thumbnail already downloaded and non-empty
    if [ -s "$filepath" ]; then
        if ! grep -qF "${filename}|" "$MAP_FILE" 2>/dev/null; then
            echo "${filename}|${full_url}" >> "$MAP_FILE"
        fi
        return 0
    fi

    local target_headers target_type
    target_headers=$(curl -s -I -L -m 3 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" "$full_url")
    target_type=$(printf '%s' "$target_headers" | grep -i "content-type:" | tail -n 1 | tr -d '\r')

    if [[ ! "$target_type" =~ "image/" ]]; then
        echo "$url_hash" >> "$DEAD_FILE"
        echo "Skip: Full URL dead/HTML ($target_type) -> $full_url" >> "$LOG_FILE"
        return 0
    fi

    curl -s -L -m 5 -A "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" "$thumb_url" -o "$tmppath"

    state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
    if [[ "$state" == "stop" ]]; then
        rm -f "$tmppath"
        exit 0
    fi

    if [ -s "$tmppath" ]; then
        local actual_mime
        actual_mime=$(file -b --mime-type "$tmppath")
        if [[ ! "$actual_mime" =~ ^image/ ]]; then
            echo "$url_hash" >> "$DEAD_FILE"
            rm -f "$tmppath"
            return 0
        fi
        if [[ "$actual_mime" == "image/webp" ]] && command -v magick &>/dev/null; then
            magick "$tmppath" "$filepath" 2>/dev/null || mv -f "$tmppath" "$filepath"
            rm -f "$tmppath"
        else
            mv -f "$tmppath" "$filepath"
        fi
        echo "${filename}|${full_url}" >> "$MAP_FILE"
        echo "Success: $filename saved." >> "$LOG_FILE"
    else
        echo "$url_hash" >> "$DEAD_FILE"
        rm -f "$tmppath"
    fi
}

python3 -u "$SCRIPT_DIR/get_ddg_links.py" "$QUERY" | while IFS='|' read -r thumb_url full_url; do
    state=$(tr -d '[:space:]' < "$CONTROL_FILE" 2>/dev/null || echo "run")
    if [[ "$state" == "stop" ]]; then
        echo "Stop signal received. Exiting." >> "$LOG_FILE"
        break
    fi

    process_item "$thumb_url" "$full_url" &
    while (( $(jobs -r -p | wc -l) >= MAX_JOBS )); do
        wait -n 2>/dev/null || break
    done
done

wait
echo "=== Pipeline finished ===" >> "$LOG_FILE"
