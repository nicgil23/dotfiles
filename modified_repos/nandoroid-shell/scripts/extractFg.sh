#!/usr/bin/env bash
set -u

SRCIMG="${1:-}"
CACHEDIR="$(realpath "${2:-}" 2>/dev/null || true)"

if [ -z "$SRCIMG" ] || [ ! -f "$SRCIMG" ] || [ -z "$CACHEDIR" ]; then
  echo "[ERROR] Source image not specified or does not exist: $SRCIMG"
  exit 1
fi

SRCHASH=$(sha256sum "$SRCIMG" | awk '{print substr($1, 1, 10)}')

DSTDIR="${CACHEDIR}/foregrounds"
DSTIMG="${DSTDIR}/${SRCHASH}.png"
GLOBAL_LOCK="${DSTDIR}/global.lock"
ACTIVE_PID_FILE="${DSTDIR}/active.pid"
mkdir -p "$DSTDIR"

# Fast-path: cache hit returns immediately without touching any lock
if [ -s "$DSTIMG" ]; then
  touch "$DSTIMG" 2>/dev/null || true
  echo "[INFO] Foreground file in cache"
  echo "FOREGROUND $DSTIMG"
  exit 0
fi

# Latest-wins cancellation: if another wallpaper's rembg is currently running,
# terminate it right away so rapid switching never piles up neural networks in RAM.
if [ -s "$ACTIVE_PID_FILE" ]; then
  old_pid=""
  old_hash=""
  read -r old_pid old_hash < "$ACTIVE_PID_FILE" 2>/dev/null || true
  if [[ "$old_pid" =~ ^[0-9]+$ ]] && [[ "$old_hash" != "$SRCHASH" ]]; then
    if kill -0 "$old_pid" 2>/dev/null; then
      echo "[INFO] Cancelling obsolete rembg run (pid=$old_pid, hash=$old_hash)"
      kill -TERM "$old_pid" 2>/dev/null || true
      pkill -TERM -P "$old_pid" 2>/dev/null || true
    fi
  fi
fi

# Serialize globally: at most ONE rembg process can ever run at a time
exec 9>"$GLOBAL_LOCK"
flock 9

# Re-check cache after acquiring lock (same hash may have just finished)
if [ -s "$DSTIMG" ]; then
  touch "$DSTIMG" 2>/dev/null || true
  echo "[INFO] Foreground file in cache"
  echo "FOREGROUND $DSTIMG"
  exit 0
fi

# Prune any orphaned *.tmp.<pid> files left behind by crashed/killed runs
for tmpf in "$DSTDIR"/*.tmp.*; do
  [ -e "$tmpf" ] || continue
  tpid="${tmpf##*.}"
  if [[ "$tpid" =~ ^[0-9]+$ ]] && ! kill -0 "$tpid" 2>/dev/null; then
    rm -f "$tmpf"
  fi
done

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
REMBG_PID=""

cleanup() {
  if [ -n "$REMBG_PID" ] && kill -0 "$REMBG_PID" 2>/dev/null; then
    kill -TERM "$REMBG_PID" 2>/dev/null || true
    pkill -TERM -P "$REMBG_PID" 2>/dev/null || true
  fi
  rm -f "$TMPIMG"
  if [ -s "$ACTIVE_PID_FILE" ]; then
    cur_pid=""
    read -r cur_pid _ < "$ACTIVE_PID_FILE" 2>/dev/null || true
    if [ "$cur_pid" = "${REMBG_PID:-$$}" ] || [ "$cur_pid" = "$$" ]; then
      rm -f "$ACTIVE_PID_FILE"
    fi
  fi
}
trap cleanup EXIT
trap 'exit 143' TERM INT

# Run rembg inside a resource-capped systemd user scope (fallback: nice + ionice)
if command -v systemd-run &> /dev/null; then
  systemd-run --user --scope --quiet \
    -p MemoryHigh=2500M \
    -p MemoryMax=3G \
    -p CPUQuota=150% \
    -p Nice=19 \
    -p IOSchedulingClass=idle \
    -- "$REMBG_CMD" i -m birefnet-general "$SRCIMG" "$TMPIMG" &> "$CACHEDIR/rembg.log" &
else
  nice -n 19 ionice -c 3 "$REMBG_CMD" i -m birefnet-general "$SRCIMG" "$TMPIMG" &> "$CACHEDIR/rembg.log" &
fi
REMBG_PID=$!
printf '%s %s\n' "$REMBG_PID" "$SRCHASH" > "${ACTIVE_PID_FILE}.tmp.$$" && mv -f "${ACTIVE_PID_FILE}.tmp.$$" "$ACTIVE_PID_FILE"

wait "$REMBG_PID"
RC=$?
REMBG_PID=""

if [ "$RC" -eq 0 ] && [ -s "$TMPIMG" ]; then
  mv -f "$TMPIMG" "$DSTIMG"
  echo "[INFO] Successfully extracted foreground"
else
  rm -f "$TMPIMG"
  echo "[ERROR] Failed to extract foreground (rc=$RC)"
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
