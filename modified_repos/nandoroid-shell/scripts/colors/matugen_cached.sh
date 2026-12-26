#!/usr/bin/env bash
# Memoized wrapper around Matugen 4.x.
# Caches extracted source colors per (realpath|mtime:size), skips idempotent runs,
# and caches dry-run lockscreen palettes & Settings scheme previews.
#
# Subcommands:
#   matugen_cached.sh image <scheme> <mode> <img_path> [--force]
#   matugen_cached.sh color <scheme> <mode> <hex> [--force]
#   matugen_cached.sh lock-json <scheme> <mode> <img_path>
#   matugen_cached.sh preview-all <mode> <img_path>

set -u

ACTION="${1:-}"
shift || true

CONFIG_FILE="$HOME/.config/matugen/config.toml"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated"
COLORS_JSON="$STATE_DIR/colors.json"
SOURCE_COLOR_FILE="$STATE_DIR/color.txt"
WALLPAPER_TXT="$STATE_DIR/wallpaper/path.txt"
HYPRLOCK_COLORS="$HOME/.config/hypr/themes/hyprlock-colors.conf"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/matugen"
SOURCE_CACHE="$CACHE_DIR/source_colors.json"
LAST_RUN_FILE="$CACHE_DIR/last_run.key"
LAST_SILHOUETTE_FILE="$CACHE_DIR/last_silhouette.txt"
LOCK_CACHE_DIR="$CACHE_DIR/lock"
PREVIEW_CACHE_DIR="$CACHE_DIR/previews"
LOCK_FILE="$CACHE_DIR/matugen_cached.lock"
RUN_LOCK="$CACHE_DIR/matugen_run.lock"

mkdir -p "$CACHE_DIR" "$LOCK_CACHE_DIR" "$PREVIEW_CACHE_DIR" "$STATE_DIR/wallpaper"

ensure_source_cache() {
    if [[ ! -s "$SOURCE_CACHE" ]]; then
        printf '{}\n' > "$SOURCE_CACHE"
    fi
}

cfg_hash() {
    if [[ -f "$CONFIG_FILE" ]]; then
        sha256sum "$CONFIG_FILE" | awk '{print $1}'
    else
        printf 'missing\n'
    fi
}

normalize_hex() {
    local h="${1#\#}"
    h="${h#0x}"
    h="$(printf '%s' "$h" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
    if [[ "$h" =~ ^[0-9a-f]{6}$ ]]; then
        printf '#%s' "$h"
    else
        return 1
    fi
}

lookup_source_hex() {
    local img_key="$1"
    ensure_source_cache
    jq -r --arg k "$img_key" '.[$k] // empty' "$SOURCE_CACHE" 2>/dev/null
}

store_source_hex() {
    local img_key="$1"
    local hex="$2"
    local norm
    norm=$(normalize_hex "$hex") || return 0
    ensure_source_cache

    exec 9>"$LOCK_FILE"
    flock -w 5 9 || true
    jq --arg k "$img_key" --arg v "$norm" '
        .[$k] = $v
        | if (keys | length) > 500 then
            (to_entries | .[-500:] | from_entries)
          else . end
    ' "$SOURCE_CACHE" > "${SOURCE_CACHE}.tmp.$$" 2>/dev/null \
        && mv -f "${SOURCE_CACHE}.tmp.$$" "$SOURCE_CACHE" \
        || rm -f "${SOURCE_CACHE}.tmp.$$"
    exec 9>&-
}

MATUGEN_TMP_LINK=""
MATUGEN_IMG=""
cleanup_tmp_link() {
    [[ -n "$MATUGEN_TMP_LINK" ]] && rm -f "$MATUGEN_TMP_LINK"
}
trap cleanup_tmp_link EXIT
trap 'cleanup_tmp_link; exit 143' TERM INT

resolve_matugen_img() {
    local real="$1"
    local magic ext actual_ext=""
    MATUGEN_IMG="$real"
    magic=$(od -An -tx1 -N12 "$real" 2>/dev/null | tr -d ' \n')
    case "$magic" in
        89504e470d0a1a0a*) actual_ext="png" ;;
        ffd8ff*) actual_ext="jpg" ;;
        52494646????????57454250*) actual_ext="webp" ;;
        47494638*) actual_ext="gif" ;;
    esac
    [[ -z "$actual_ext" ]] && return 0

    ext="${real##*.}"
    ext="${ext,,}"
    [[ "$ext" == "jpeg" ]] && ext="jpg"
    if [[ "$ext" != "$actual_ext" ]]; then
        cleanup_tmp_link
        MATUGEN_TMP_LINK="/tmp/matugen_ext_fix.${BASHPID}.${actual_ext}"
        ln -sf "$real" "$MATUGEN_TMP_LINK"
        MATUGEN_IMG="$MATUGEN_TMP_LINK"
    fi
}

extract_source_hex_dry() {
    local real="$1"
    local mode="$2"
    local raw rc=0
    resolve_matugen_img "$real"
    raw=$(matugen --dry-run -t scheme-tonal-spot -m "$mode" image "$MATUGEN_IMG" --source-color-index 0 -j hex --old-json-output 2>/dev/null) || rc=$?
    cleanup_tmp_link
    [[ "$rc" -ne 0 ]] && return "$rc"
    printf '%s' "$raw" | jq -r '
        .colors.source_color.default // .colors.source_color.dark // .colors.source_color.light // empty
    ' 2>/dev/null
}

resolve_source_hex() {
    local real="$1"
    local mode="$2"
    local stat_sig img_key cached hex
    stat_sig=$(stat -c '%Y:%s' "$real" 2>/dev/null) || return 1
    img_key="${real}|${stat_sig}"
    cached=$(lookup_source_hex "$img_key")
    if [[ -n "$cached" ]]; then
        printf '%s' "$cached"
        return 0
    fi
    hex=$(extract_source_hex_dry "$real" "$mode") || return 1
    hex=$(normalize_hex "$hex") || return 1
    store_source_hex "$img_key" "$hex"
    printf '%s' "$hex"
}

update_wallpaper_metadata() {
    local real="$1"
    local prev_sil=""
    printf '%s\n' "$real" > "${WALLPAPER_TXT}.tmp.$$" && mv -f "${WALLPAPER_TXT}.tmp.$$" "$WALLPAPER_TXT"

    if [[ -f "$HYPRLOCK_COLORS" ]]; then
        python3 - "$HYPRLOCK_COLORS" "$real" <<'PYEOF'
import sys
path, wp = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    lines = f.readlines()
out = []
replaced = False
for line in lines:
    if line.lstrip().startswith("$background_image"):
        out.append(f"$background_image = {wp}\n")
        replaced = True
    else:
        out.append(line)
if not replaced:
    out.append(f"\n$background_image = {wp}\n")
with open(path, "w", encoding="utf-8") as f:
    f.writelines(out)
PYEOF
    fi

    [[ -f "$LAST_SILHOUETTE_FILE" ]] && read -r prev_sil < "$LAST_SILHOUETTE_FILE"
    if [[ "$real" != "$prev_sil" ]]; then
        printf '%s\n' "$real" > "${LAST_SILHOUETTE_FILE}.tmp.$$" && mv -f "${LAST_SILHOUETTE_FILE}.tmp.$$" "$LAST_SILHOUETTE_FILE"
        if [[ -x "$HOME/.config/hypr/scripts/generate_silhouette.sh" ]]; then
            "$HOME/.config/hypr/scripts/generate_silhouette.sh" "$real" >/dev/null 2>&1 &
        fi
    fi
}

case "$ACTION" in
    image)
        SCHEME="${1:-scheme-tonal-spot}"
        MODE="${2:-dark}"
        IMG_PATH="${3:-}"
        FORCE="${4:-}"

        if [[ -z "$IMG_PATH" || ! -f "$IMG_PATH" ]]; then
            echo "matugen_cached: image file not found: $IMG_PATH" >&2
            exit 1
        fi

        exec 8>"$RUN_LOCK"
        flock -w 30 8 || exit 1

        REAL=$(realpath "$IMG_PATH")
        STAT_SIG=$(stat -c '%Y:%s' "$REAL")
        IMG_KEY="${REAL}|${STAT_SIG}"
        CFG_H=$(cfg_hash)
        RUN_KEY=$(printf '%s' "image|${IMG_KEY}|${SCHEME}|${MODE}|${CFG_H}" | sha256sum | awk '{print $1}')

        if [[ "$FORCE" != "--force" && -f "$LAST_RUN_FILE" && -s "$COLORS_JSON" ]]; then
            PREV_KEY=""
            read -r PREV_KEY < "$LAST_RUN_FILE"
            if [[ "$RUN_KEY" == "$PREV_KEY" ]]; then
                exit 0
            fi
        fi

        CACHED_HEX=$(lookup_source_hex "$IMG_KEY")
        if [[ -n "$CACHED_HEX" ]]; then
            matugen -c "$CONFIG_FILE" -t "$SCHEME" -m "$MODE" color hex "$CACHED_HEX" || exit $?
            update_wallpaper_metadata "$REAL"
        else
            resolve_matugen_img "$REAL"
            matugen -c "$CONFIG_FILE" -t "$SCHEME" -m "$MODE" image "$MATUGEN_IMG" --source-color-index 0 || exit $?
            if [[ "$MATUGEN_IMG" != "$REAL" ]]; then
                update_wallpaper_metadata "$REAL"
            fi
            if [[ -s "$SOURCE_COLOR_FILE" ]]; then
                HEX=$(tr -d '[:space:]' < "$SOURCE_COLOR_FILE")
                store_source_hex "$IMG_KEY" "$HEX"
            fi
            printf '%s\n' "$REAL" > "${LAST_SILHOUETTE_FILE}.tmp.$$" && mv -f "${LAST_SILHOUETTE_FILE}.tmp.$$" "$LAST_SILHOUETTE_FILE"
        fi

        printf '%s\n' "$RUN_KEY" > "${LAST_RUN_FILE}.tmp.$$" && mv -f "${LAST_RUN_FILE}.tmp.$$" "$LAST_RUN_FILE"
        ;;

    color)
        SCHEME="${1:-scheme-tonal-spot}"
        MODE="${2:-dark}"
        RAW_HEX="${3:-}"
        FORCE="${4:-}"

        HEX=$(normalize_hex "$RAW_HEX") || {
            echo "matugen_cached: invalid hex color: $RAW_HEX" >&2
            exit 1
        }

        exec 8>"$RUN_LOCK"
        flock -w 30 8 || exit 1

        CFG_H=$(cfg_hash)
        RUN_KEY=$(printf '%s' "color|${HEX}|${SCHEME}|${MODE}|${CFG_H}" | sha256sum | awk '{print $1}')

        if [[ "$FORCE" != "--force" && -f "$LAST_RUN_FILE" && -s "$COLORS_JSON" ]]; then
            PREV_KEY=""
            read -r PREV_KEY < "$LAST_RUN_FILE"
            if [[ "$RUN_KEY" == "$PREV_KEY" ]]; then
                exit 0
            fi
        fi

        matugen -c "$CONFIG_FILE" -t "$SCHEME" -m "$MODE" color hex "$HEX" || exit $?
        printf '%s\n' "$RUN_KEY" > "${LAST_RUN_FILE}.tmp.$$" && mv -f "${LAST_RUN_FILE}.tmp.$$" "$LAST_RUN_FILE"
        ;;

    lock-json)
        SCHEME="${1:-scheme-tonal-spot}"
        MODE="${2:-dark}"
        IMG_PATH="${3:-}"

        if [[ -z "$IMG_PATH" || ! -f "$IMG_PATH" ]]; then
            echo "matugen_cached: image file not found: $IMG_PATH" >&2
            exit 1
        fi

        exec 8>"$RUN_LOCK"
        flock -w 30 8 || exit 1

        REAL=$(realpath "$IMG_PATH")
        SOURCE_HEX=$(resolve_source_hex "$REAL" "$MODE") || exit 1
        HEX_CLEAN="${SOURCE_HEX#\#}"
        OUT_FILE="$LOCK_CACHE_DIR/${HEX_CLEAN}_${SCHEME}_${MODE}.json"

        if [[ -s "$OUT_FILE" ]]; then
            cat "$OUT_FILE"
            exit 0
        fi

        RAW=$(matugen --dry-run -t "$SCHEME" -m "$MODE" color hex "$SOURCE_HEX" -j hex --old-json-output 2>/dev/null) || exit 1
        FLAT=$(printf '%s' "$RAW" | jq --arg mode "$MODE" '.colors | with_entries(.value = (.value[$mode] // .value["default"]))' 2>/dev/null) || exit 1
        printf '%s\n' "$FLAT" > "${OUT_FILE}.tmp.$$" && mv -f "${OUT_FILE}.tmp.$$" "$OUT_FILE"
        printf '%s\n' "$FLAT"
        ;;

    preview-all)
        MODE="${1:-dark}"
        IMG_PATH="${2:-}"

        if [[ -z "$IMG_PATH" || ! -f "$IMG_PATH" ]]; then
            echo "matugen_cached: image file not found: $IMG_PATH" >&2
            exit 1
        fi

        exec 8>"$RUN_LOCK"
        flock -w 30 8 || exit 1

        REAL=$(realpath "$IMG_PATH")
        SOURCE_HEX=$(resolve_source_hex "$REAL" "$MODE") || exit 1
        HEX_CLEAN="${SOURCE_HEX#\#}"
        OUT_FILE="$PREVIEW_CACHE_DIR/${HEX_CLEAN}_${MODE}.json"

        if [[ -s "$OUT_FILE" ]]; then
            cat "$OUT_FILE"
            exit 0
        fi

        SCHEMES=(
            scheme-content
            scheme-expressive
            scheme-fidelity
            scheme-fruit-salad
            scheme-monochrome
            scheme-neutral
            scheme-rainbow
            scheme-tonal-spot
        )

        ENTRIES_JSON="{}"
        for S in "${SCHEMES[@]}"; do
            RAW=$(matugen --dry-run -t "$S" -m "$MODE" color hex "$SOURCE_HEX" -j hex --old-json-output 2>/dev/null) || continue
            SWATCH=$(printf '%s' "$RAW" | jq -c --arg mode "$MODE" '
                def tone(k): (.colors[k][$mode] // .colors[k].default // empty);
                if $mode == "light" then
                    [(tone("primary_container") // tone("primary")),
                     (tone("secondary_container") // tone("secondary")),
                     (tone("tertiary_container") // tone("tertiary"))]
                else
                    [tone("primary"), tone("secondary"), tone("tertiary")]
                end
            ' 2>/dev/null) || continue
            ENTRIES_JSON=$(jq -c --arg s "$S" --argjson sw "$SWATCH" '.[$s] = $sw' <<<"$ENTRIES_JSON")
        done

        RESULT=$(jq -cn --arg hex "$SOURCE_HEX" --argjson schemes "$ENTRIES_JSON" '{sourceHex: $hex, schemes: $schemes}')
        printf '%s\n' "$RESULT" > "${OUT_FILE}.tmp.$$" && mv -f "${OUT_FILE}.tmp.$$" "$OUT_FILE"
        printf '%s\n' "$RESULT"
        ;;

    *)
        echo "Usage: matugen_cached.sh {image|color|lock-json|preview-all} ..." >&2
        exit 1
        ;;
esac
