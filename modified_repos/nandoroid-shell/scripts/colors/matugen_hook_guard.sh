#!/usr/bin/env bash
# Content-hash guard for Matugen post-hooks.
# Usage: matugen_hook_guard.sh <hook_name> <file_to_hash> -- <command...>

HOOK_NAME="$1"
TARGET_FILE="$2"
shift 2 || exit 1

if [[ "${1:-}" == "--" ]]; then
    shift
fi

if [[ -z "$HOOK_NAME" || -z "$TARGET_FILE" || "$#" -eq 0 ]]; then
    exit 1
fi

if [[ ! -f "$TARGET_FILE" ]]; then
    exit 0
fi

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/matugen/hook_hashes"
mkdir -p "$CACHE_DIR"
HASH_FILE="$CACHE_DIR/${HOOK_NAME}.sha"

NEW_HASH=$(sha256sum "$TARGET_FILE" 2>/dev/null | awk '{print $1}')
OLD_HASH=""
[[ -f "$HASH_FILE" ]] && read -r OLD_HASH < "$HASH_FILE"

if [[ -n "$NEW_HASH" && "$NEW_HASH" == "$OLD_HASH" ]]; then
    exit 0
fi

"$@"
STATUS=$?

if [[ $STATUS -eq 0 && -n "$NEW_HASH" ]]; then
    printf '%s\n' "$NEW_HASH" > "${HASH_FILE}.tmp.$$" && mv -f "${HASH_FILE}.tmp.$$" "$HASH_FILE"
fi

exit $STATUS
