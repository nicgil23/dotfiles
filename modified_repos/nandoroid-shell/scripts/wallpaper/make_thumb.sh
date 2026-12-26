#!/usr/bin/env bash
# Generate a persistent WebP thumbnail atomically for images and videos.
# Usage: make_thumb.sh <src_path> <dst_path> <bucket>

set -u

SRC="${1:-}"
DST="${2:-}"
BUCKET="${3:-512}"

if [[ -z "$SRC" || -z "$DST" || ! -f "$SRC" ]]; then
    exit 1
fi

if [[ -s "$DST" ]]; then
    exit 0
fi

mkdir -p "$(dirname "$DST")"
TMP="${DST}.tmp.$$"
trap 'rm -f "$TMP"' EXIT

LOWER="${SRC,,}"
case "$LOWER" in
    *.mp4|*.webm|*.mkv|*.mov)
        if command -v ffmpeg >/dev/null 2>&1; then
            ffmpeg -y -loglevel error -ss 1 -i "$SRC" -frames:v 1 -vf "scale='min(${BUCKET},iw)':-2" -c:v libwebp -q:v 80 "$TMP" 2>/dev/null \
                || ffmpeg -y -loglevel error -ss 0 -i "$SRC" -frames:v 1 -vf "scale='min(${BUCKET},iw)':-2" -c:v libwebp -q:v 80 "$TMP" 2>/dev/null
        else
            exit 1
        fi
        ;;
    *)
        if command -v magick >/dev/null 2>&1; then
            magick "${SRC}[0]" -auto-orient -thumbnail "${BUCKET}x${BUCKET}>" -quality 82 "$TMP" 2>/dev/null
        else
            exit 1
        fi
        ;;
esac

if [[ -s "$TMP" ]]; then
    mv -f "$TMP" "$DST"
    exit 0
fi

exit 1
