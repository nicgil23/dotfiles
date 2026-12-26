#!/usr/bin/env bash
# presets.sh - manage shell config presets
# Usage:
#   presets.sh --save <name> [description]
#   presets.sh --remove <name>
#   presets.sh --apply <name>

CONFIG_DIR="$HOME/.config/nandoroid"
CONFIG_FILE="$CONFIG_DIR/config.json"
PRESETS_DIR="$CONFIG_DIR/presets"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MATUGEN_CACHED="$SCRIPT_DIR/colors/matugen_cached.sh"

# Matugen-generated files watched by Quickshell (see core/Directories.qml)
COLOR_JSON="$HOME/.local/state/quickshell/user/generated/colors.json"
LOCK_COLOR_JSON="$HOME/.local/state/quickshell/user/generated/lockscreencolors.json"

mkdir -p "$PRESETS_DIR"

action="$1"
name="$2"

if [ -z "$name" ]; then
    echo "Error: missing preset name" >&2
    exit 1
fi

theme_tuple() {
    jq -r '[
        (.appearance.background.matugen // false | tostring),
        (.appearance.background.wallpaperPath // ""),
        (.appearance.background.matugenScheme // "scheme-tonal-spot"),
        (.appearance.background.darkmode // true | tostring),
        (.appearance.background.matugenCustomColor // .appearance.palette.accentColor // .palette.accentColor // ""),
        (.appearance.background.matugenThemeFile // ""),
        (.appearance.background.matugenSource // "desktop"),
        (.lock.useSeparateWallpaper // false | tostring),
        (.lock.wallpaperPath // "")
    ] | @tsv'
}

case "$action" in
    --save)
        description="$3"
        jq 'del(._presetMeta) | del(.github.githubToken)' "$CONFIG_FILE" > "$PRESETS_DIR/${name}.json"
        if [ -n "$description" ]; then
            jq --arg desc "$description" '._presetMeta = {"description": $desc}' \
                "$PRESETS_DIR/${name}.json" > "$PRESETS_DIR/${name}.json.tmp" \
                && mv "$PRESETS_DIR/${name}.json.tmp" "$PRESETS_DIR/${name}.json"
        fi
        ;;
    --remove)
        rm -f "$PRESETS_DIR/${name}.json"
        ;;
    --apply)
        preset_file="$PRESETS_DIR/${name}.json"
        if [ ! -f "$preset_file" ]; then
            echo "Error: preset not found: $name" >&2
            exit 1
        fi

        old_tuple=""
        [ -f "$CONFIG_FILE" ] && old_tuple=$(theme_tuple < "$CONFIG_FILE")

        merged_json=$(jq -s '.[0] * .[1] | del(._presetMeta)' "$CONFIG_FILE" "$preset_file")

        IFS=$'\t' read -r matugen_enabled desktop_wp_raw scheme darkmode custom_color theme_file matugen_source lock_sep lock_wp_raw \
            <<<"$(printf '%s' "$merged_json" | theme_tuple)"

        [ "$darkmode" = "true" ] && mode="dark" || mode="light"
        desktop_wallpaper="${desktop_wp_raw#file://}"
        lock_wallpaper="${lock_wp_raw#file://}"

        new_tuple=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
            "$matugen_enabled" "$desktop_wp_raw" "$scheme" "$darkmode" "$custom_color" "$theme_file" "$matugen_source" "$lock_sep" "$lock_wp_raw")

        refresh_lock_colors() {
            [ "$lock_sep" = "true" ] || return 0

            lock_scheme="$scheme"
            if [ "$matugen_enabled" = "false" ]; then
                lock_scheme="scheme-tonal-spot"
            fi

            if [ "$matugen_source" = "lockscreen" ]; then
                cp -f "$COLOR_JSON" "$LOCK_COLOR_JSON"
                return 0
            fi

            [ -n "$lock_wallpaper" ] && [ -f "$lock_wallpaper" ] || return 0

            if [ "$lock_wallpaper" = "$desktop_wallpaper" ]; then
                cp -f "$COLOR_JSON" "$LOCK_COLOR_JSON"
            else
                lock_json=$("$MATUGEN_CACHED" lock-json "$lock_scheme" "$mode" "$lock_wallpaper" 2>/dev/null)
                if [ -n "$lock_json" ]; then
                    if ! [ -f "$LOCK_COLOR_JSON" ] || [ "$(cat "$LOCK_COLOR_JSON" 2>/dev/null)" != "$lock_json" ]; then
                        printf '%s\n' "$lock_json" > "${LOCK_COLOR_JSON}.tmp.$$" && mv -f "${LOCK_COLOR_JSON}.tmp.$$" "$LOCK_COLOR_JSON"
                    fi
                fi
            fi
        }

        if [ "$matugen_enabled" = "false" ] && [ -n "$custom_color" ] && [ "$custom_color" != "null" ] && [ "$custom_color" != '""' ]; then
            custom_color_clean="${custom_color#\#}"
            merged_json=$(printf '%s' "$merged_json" | jq --arg c "#$custom_color_clean" '.appearance.background.matugenCustomColor = $c | .appearance.palette.accentColor = $c')
        fi

        # Write config.json FIRST so matugen post-hooks (apply_system_theme.sh) read the new darkmode/scheme
        printf '%s\n' "$merged_json" > "${CONFIG_FILE}.tmp" && mv "${CONFIG_FILE}.tmp" "$CONFIG_FILE"

        # Skip Matugen entirely if theme tuple did not change and colors.json already exists
        if [ "$old_tuple" = "$new_tuple" ] && [ -s "$COLOR_JSON" ]; then
            exit 0
        fi

        if [ "$matugen_enabled" = "false" ] && [ -n "$custom_color" ] && [ "$custom_color" != "null" ] && [ "$custom_color" != '""' ]; then
            "$MATUGEN_CACHED" color "scheme-tonal-spot" "$mode" "#${custom_color#\#}"
            refresh_lock_colors
        elif [ "$matugen_enabled" = "false" ] && [ -n "$theme_file" ] && [ "$theme_file" != "null" ]; then
            theme_source="$SCRIPT_DIR/../assets/themes/$theme_file"
            [ -f "$theme_source" ] && cp -f "$theme_source" "$COLOR_JSON"
            if [ "$lock_sep" = "true" ]; then
                cp -f "$COLOR_JSON" "$LOCK_COLOR_JSON"
            fi
        else
            if [ -n "$desktop_wallpaper" ] && [ -f "$desktop_wallpaper" ]; then
                "$MATUGEN_CACHED" image "$scheme" "$mode" "$desktop_wallpaper"
            fi
            refresh_lock_colors
        fi
        ;;
    *)
        echo "Error: unknown action: $action" >&2
        exit 1
        ;;
esac
