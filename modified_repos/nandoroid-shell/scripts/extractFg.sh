#!/usr/bin/env bash
SRCIMG="$1"
CACHEDIR=$(realpath "$2")

if [ -z "$SRCIMG" ] || [ ! -f "$SRCIMG" ]; then
  echo "[ERROR] Source image not specified or does not exist: $SRCIMG"
  exit 1
fi

SRCHASH=$(sha256sum "$SRCIMG" | awk '{print substr($1, 1, 10)}')

DSTDIR="${CACHEDIR}/foregrounds"
DSTIMG="${DSTDIR}/${SRCHASH}.png"
LOCKFILE="${DSTDIR}/${SRCHASH}.lock"
mkdir -p "$DSTDIR"

# Acquire exclusive lock per image hash to prevent duplicate parallel rembg runs
exec 9>"$LOCKFILE"
flock 9

# Only process wallpaper if non-empty cached output does not exist
if [ -s "$DSTIMG" ]; then
  touch "$DSTIMG" 2>/dev/null || true
  echo "[INFO] Foreground file in cache"
  echo "FOREGROUND $DSTIMG"
  exit 0
fi

echo "[INFO] Extracting wallpaper foreground"

# Resolve rembg command (fallback to ~/.local/bin/rembg if not in PATH)
REMBG_CMD="rembg"
if ! command -v rembg &> /dev/null; then
  if [ -f "$HOME/.local/bin/rembg" ]; then
    REMBG_CMD="$HOME/.local/bin/rembg"
  else
    echo "[ERROR] rembg command not found in PATH or in $HOME/.local/bin/rembg"
    exit 1
  fi
fi

TMPIMG="${DSTIMG}.tmp.$$"
trap 'rm -f "$TMPIMG"' EXIT

if $REMBG_CMD i -m birefnet-general "$SRCIMG" "$TMPIMG" &> "$CACHEDIR/rembg.log" && [ -s "$TMPIMG" ]; then
  mv -f "$TMPIMG" "$DSTIMG"
  echo "[INFO] Successfully extracted foreground"
else
  rm -f "$TMPIMG"
  echo "[ERROR] Failed to extract foreground"
  echo "[INFO] Find log in ${CACHEDIR}/rembg.log"
  exit 1
fi

# Soft LRU pruning: keep cache under 250 MB / 30 files (never remove just-created file)
MAX_FILES=30
MAX_BYTES=$((250 * 1024 * 1024))
mapfile -t cached_files < <(find "$DSTDIR" -maxdepth 1 -type f -name '*.png' -printf '%T@ %s %p\n' 2>/dev/null | sort -n)
total_files=${#cached_files[@]}
total_bytes=0
for entry in "${cached_files[@]}"; do
  sz="${entry#* }"
  sz="${sz%% *}"
  total_bytes=$((total_bytes + sz))
done

idx=0
while (( (total_files > MAX_FILES || total_bytes > MAX_BYTES) && idx < ${#cached_files[@]} )); do
  entry="${cached_files[$idx]}"
  sz="${entry#* }"
  sz="${sz%% *}"
  fpath="${entry#* }"
  fpath="${fpath#* }"
  idx=$((idx + 1))
  if [[ "$fpath" == "$DSTIMG" ]]; then
    continue
  fi
  rm -f "$fpath"
  total_files=$((total_files - 1))
  total_bytes=$((total_bytes - sz))
done

echo "FOREGROUND $DSTIMG"
