#!/usr/bin/env bash
# Compute and cache top-strip mean lightness for desktop statusbar and lockscreen wallpaper.
# Output: "<topMean> <lockMean>" (either may be empty if input path is missing).

set -u

DESKTOP_WP="${1:-}"
LOCK_WP="${2:-}"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nandoroid"
CACHE_FILE="$CACHE_DIR/wallpaper_lightness.json"
LOCK_FILE="$CACHE_DIR/wallpaper_lightness.lock"

mkdir -p "$CACHE_DIR"

wp_key() {
    local p="$1"
    [[ -n "$p" && -f "$p" ]] || return 1
    local real sig
    real=$(realpath "$p") || return 1
    sig=$(stat -c '%Y:%s' "$real" 2>/dev/null) || return 1
    printf '%s|%s' "$real" "$sig"
}

lookup_entry() {
    local k="$1"
    local field="$2"
    [[ ! -s "$CACHE_FILE" ]] && return 0
    jq -r --arg k "$k" --arg f "$field" '.[$k][$f] // empty' "$CACHE_FILE" 2>/dev/null
}

store_entry() {
    local k="$1"
    local top_val="${2:-}"
    local lock_val="${3:-}"
    exec 9>"$LOCK_FILE"
    flock -w 5 9 || true
    [[ ! -s "$CACHE_FILE" ]] && printf '{}\n' > "$CACHE_FILE"
    jq --arg k "$k" --arg t "$top_val" --arg l "$lock_val" '
        .[$k] = ((.[$k] // {})
            + (if $t != "" then {topMean: ($t | tonumber)} else {} end)
            + (if $l != "" then {lockMean: ($l | tonumber)} else {} end))
        | if (keys | length) > 500 then
            (to_entries | .[-500:] | from_entries)
          else . end
    ' "$CACHE_FILE" > "${CACHE_FILE}.tmp.$$" 2>/dev/null \
        && mv -f "${CACHE_FILE}.tmp.$$" "$CACHE_FILE" \
        || rm -f "${CACHE_FILE}.tmp.$$"
    exec 9>&-
}

DK=""
LK=""
[[ -n "$DESKTOP_WP" && -f "$DESKTOP_WP" ]] && DK=$(wp_key "$DESKTOP_WP" || true)
[[ -n "$LOCK_WP" && -f "$LOCK_WP" ]] && LK=$(wp_key "$LOCK_WP" || true)

TOP_MEAN=""
LOCK_MEAN=""

[[ -n "$DK" ]] && TOP_MEAN=$(lookup_entry "$DK" "topMean")
[[ -n "$LK" ]] && LOCK_MEAN=$(lookup_entry "$LK" "lockMean")

# Same wallpaper & both missing: single magick decode with mpr:orig
if [[ -n "$DK" && "$DK" == "$LK" && ( -z "$TOP_MEAN" || -z "$LOCK_MEAN" ) ]]; then
    REAL_D=$(realpath "$DESKTOP_WP")
    OUT=$(magick "${REAL_D}[0]" -write mpr:orig +delete \
        \( mpr:orig -gravity North -crop 100%x40+0+0 -colorspace Gray -scale 1x1! -format '%[fx:mean]\n' -write info: +delete \) \
        \( mpr:orig -gravity North -crop 50%x30%+0+30% -scale 1x1! -format '%[fx:mean]\n' -write info: +delete \) \
        null: 2>/dev/null)
    TOP_MEAN=$(printf '%s\n' "$OUT" | sed -n '1p' | tr -d '[:space:]')
    LOCK_MEAN=$(printf '%s\n' "$OUT" | sed -n '2p' | tr -d '[:space:]')
    if [[ -n "$TOP_MEAN" || -n "$LOCK_MEAN" ]]; then
        store_entry "$DK" "$TOP_MEAN" "$LOCK_MEAN"
    fi
else
    if [[ -n "$DK" && -z "$TOP_MEAN" ]]; then
        REAL_D=$(realpath "$DESKTOP_WP")
        TOP_MEAN=$(magick "${REAL_D}[0]" -gravity North -crop 100%x40+0+0 -colorspace Gray -scale 1x1! -format '%[fx:mean]' info: 2>/dev/null | tr -d '[:space:]')
        [[ -n "$TOP_MEAN" ]] && store_entry "$DK" "$TOP_MEAN" ""
    fi
    if [[ -n "$LK" && -z "$LOCK_MEAN" ]]; then
        REAL_L=$(realpath "$LOCK_WP")
        LOCK_MEAN=$(magick "${REAL_L}[0]" -gravity North -crop 50%x30%+0+30% -scale 1x1! -format '%[fx:mean]' info: 2>/dev/null | tr -d '[:space:]')
        [[ -n "$LOCK_MEAN" ]] && store_entry "$LK" "" "$LOCK_MEAN"
    fi
fi

printf '%s %s\n' "${TOP_MEAN:-}" "${LOCK_MEAN:-}"
