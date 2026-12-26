#!/usr/bin/env bash

# Advanced Matugen Integration: Apply colors to KDE, GTK, and Neovim.
# Called as a post-hook in matugen config.toml.

CONFIG_FILE="$HOME/.config/nandoroid/config.json"
VENV_PATH="$HOME/.local/share/nandoroid/venv"
XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
COLOR_FILE="$XDG_STATE_HOME/quickshell/user/generated/color.txt"
COLORS_JSON="$XDG_STATE_HOME/quickshell/user/generated/colors.json"
HASH_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/matugen/hook_hashes"
mkdir -p "$HASH_DIR"

exec 9>"$HASH_DIR/apply_system_theme.lock"
flock -w 15 9 || exit 0

# Extract both settings in a single jq invocation
MATUGEN_SCHEME="scheme-tonal-spot"
DARK_MODE="true"
if [[ -f "$CONFIG_FILE" ]]; then
    IFS=$'\t' read -r _scheme _dark < <(
        jq -r '[(.appearance.background.matugenScheme // "scheme-tonal-spot"), ((.appearance.background.darkmode // true) | tostring | ascii_downcase)] | @tsv' "$CONFIG_FILE" 2>/dev/null
    )
    [[ -n "$_scheme" ]] && MATUGEN_SCHEME="$_scheme"
    [[ -n "$_dark" ]] && DARK_MODE="$_dark"
fi

# 1. Update GTK Themes (only set gsettings / bounce when changed)
desired_scheme="prefer-light"
[[ "$DARK_MODE" == "true" ]] && desired_scheme="prefer-dark"

current_scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")
if [[ "$current_scheme" != "$desired_scheme" ]]; then
    gsettings set org.gnome.desktop.interface color-scheme "$desired_scheme"
fi

current_gtk_theme=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")
# Self-heal if interrupted bounce left GTK stuck on a fallback/empty theme
if [[ -z "$current_gtk_theme" || "$current_gtk_theme" == "Default" || "$current_gtk_theme" == "Adwaita" ]]; then
    ini_theme=""
    if [[ -f "$HOME/.config/gtk-3.0/settings.ini" ]]; then
        ini_theme=$(awk -F= '/^gtk-theme-name=/{print $2; exit}' "$HOME/.config/gtk-3.0/settings.ini" 2>/dev/null | tr -d '\r')
    fi
    if [[ -n "$ini_theme" && "$ini_theme" != "Default" && "$ini_theme" != "Adwaita" ]]; then
        current_gtk_theme="$ini_theme"
    else
        current_gtk_theme="adw-gtk3"
        [[ "$DARK_MODE" == "true" ]] && current_gtk_theme="adw-gtk3-dark"
    fi
    gsettings set org.gnome.desktop.interface gtk-theme "$current_gtk_theme"
fi

if [[ "$current_gtk_theme" == "adw-gtk3-dark" || "$current_gtk_theme" == "adw-gtk3" ]]; then
    desired_gtk="adw-gtk3"
    [[ "$DARK_MODE" == "true" ]] && desired_gtk="adw-gtk3-dark"
    if [[ "$current_gtk_theme" != "$desired_gtk" ]]; then
        gsettings set org.gnome.desktop.interface gtk-theme "$desired_gtk"
        current_gtk_theme="$desired_gtk"
    fi
fi

# Hash combined GTK CSS + dark mode; bounce theme only if content actually changed
gtk_hash=$(
    {
        [[ -f "$HOME/.config/gtk-3.0/gtk.css" ]] && sha256sum "$HOME/.config/gtk-3.0/gtk.css"
        [[ -f "$HOME/.config/gtk-4.0/gtk.css" ]] && sha256sum "$HOME/.config/gtk-4.0/gtk.css"
        printf '%s\n' "$DARK_MODE"
    } | sha256sum | awk '{print $1}'
)
gtk_state_file="$HASH_DIR/gtk_state.sha"
old_gtk_hash=""
[[ -f "$gtk_state_file" ]] && read -r old_gtk_hash < "$gtk_state_file"

_BOUNCING_GTK=0
_TARGET_GTK_THEME=""
_restore_gtk_on_exit() {
    if [[ "$_BOUNCING_GTK" -eq 1 && -n "$_TARGET_GTK_THEME" ]]; then
        gsettings set org.gnome.desktop.interface gtk-theme "$_TARGET_GTK_THEME" 2>/dev/null || true
        _BOUNCING_GTK=0
    fi
}
trap _restore_gtk_on_exit EXIT
trap '_restore_gtk_on_exit; exit 143' TERM INT

if [[ -n "$current_gtk_theme" && "$gtk_hash" != "$old_gtk_hash" ]]; then
    if [[ "$current_gtk_theme" == "Default" ]]; then
        fallback_theme="Adwaita"
    else
        fallback_theme="Default"
    fi
    _TARGET_GTK_THEME="$current_gtk_theme"
    _BOUNCING_GTK=1
    gsettings set org.gnome.desktop.interface gtk-theme "$fallback_theme"
    sleep 0.2
    gsettings set org.gnome.desktop.interface gtk-theme "$current_gtk_theme"
    _BOUNCING_GTK=0
    printf '%s\n' "$gtk_hash" > "${gtk_state_file}.tmp.$$" && mv -f "${gtk_state_file}.tmp.$$" "$gtk_state_file"
fi

# 2. Update KDE (only restart when color/mode/scheme changed)
if [[ -d "$VENV_PATH" && -f "$COLOR_FILE" ]]; then
    COLOR=$(tr -d '\n' < "$COLOR_FILE")

    # Force ignore external virtualenv variable to avoid conflicts
    unset ILLOGICAL_IMPULSE_VIRTUAL_ENV

    case "$MATUGEN_SCHEME" in
        scheme-content) sv_num=0 ;;
        scheme-expressive) sv_num=1 ;;
        scheme-fidelity) sv_num=2 ;;
        scheme-monochrome) sv_num=3 ;;
        scheme-neutral) sv_num=4 ;;
        scheme-tonal-spot) sv_num=5 ;;
        scheme-vibrant) sv_num=6 ;;
        scheme-rainbow) sv_num=7 ;;
        scheme-fruit-salad) sv_num=8 ;;
        *) sv_num=5 ;;
    esac

    MODE_FLAG="-l"
    [[ "$DARK_MODE" == "true" ]] && MODE_FLAG="-d"

    kde_state="${COLOR}|${MODE_FLAG}|${sv_num}"
    kde_state_file="$HASH_DIR/kde_state.sha"
    old_kde_state=""
    [[ -f "$kde_state_file" ]] && read -r old_kde_state < "$kde_state_file"

    if [[ "$kde_state" != "$old_kde_state" ]]; then
        pkill -f "[k]de-material-you-colors" || true
        "$VENV_PATH/bin/kde-material-you-colors" "$MODE_FLAG" --color "$COLOR" -sv "$sv_num" >/dev/null 2>&1 &
        printf '%s\n' "$kde_state" > "${kde_state_file}.tmp.$$" && mv -f "${kde_state_file}.tmp.$$" "$kde_state_file"
    fi
fi

# 3. Reload Neovim colors (only when colors.json changed and nvim is running)
if [[ -f "$COLORS_JSON" ]]; then
    nvim_hash=$(sha256sum "$COLORS_JSON" | awk '{print $1}')
    nvim_state_file="$HASH_DIR/nvim_state.sha"
    old_nvim_hash=""
    [[ -f "$nvim_state_file" ]] && read -r old_nvim_hash < "$nvim_state_file"

    if [[ "$nvim_hash" != "$old_nvim_hash" ]]; then
        pgrep -x nvim >/dev/null && pkill -USR1 nvim || true
        printf '%s\n' "$nvim_hash" > "${nvim_state_file}.tmp.$$" && mv -f "${nvim_state_file}.tmp.$$" "$nvim_state_file"
    fi
fi
