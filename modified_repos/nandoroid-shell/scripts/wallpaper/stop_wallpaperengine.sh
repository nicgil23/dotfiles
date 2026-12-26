#!/usr/bin/env bash
set -u

# Cleanly stops linux-wallpaperengine and any child processes under /opt/linux-wallpaperengine/
# (e.g., CEF renderer/gpu/zygote processes). Uses cmdline matching instead of `pkill -x`
# because "linux-wallpaperengine" is 21 chars (> Linux's 15-char TASK_COMM_LEN limit),
# and avoids matching the external Electron GUI app "linux-wallpaper-engine" (with hyphen).

find_pids() {
    local proc_dir pid stat_line state arg0 arg1 exe
    for proc_dir in /proc/[0-9]*; do
        pid="${proc_dir#/proc/}"
        [[ "$pid" == "$$" || "$pid" == "$PPID" ]] && continue
        [[ -r "$proc_dir/cmdline" ]] || continue

        # Skip zombie processes (already exited, waiting to be reaped)
        if [[ -r "$proc_dir/stat" ]]; then
            read -r stat_line < "$proc_dir/stat" 2>/dev/null || true
            state="${stat_line##*) }"
            [[ "${state:0:1}" == "Z" ]] && continue
        fi

        local -a args=()
        mapfile -d '' -t args < "$proc_dir/cmdline" 2>/dev/null || continue
        [[ ${#args[@]} -eq 0 ]] && continue

        arg0="${args[0]}"
        arg1="${args[1]:-}"

        # Exclude this script itself
        if [[ "$arg0" == *stop_wallpaperengine* || "$arg1" == *stop_wallpaperengine* ]]; then
            continue
        fi

        # Match binary, wrapper script, or /opt/linux-wallpaperengine/ child processes
        if [[ "$arg0" == *"/opt/linux-wallpaperengine/"* ]] \
            || [[ "$arg0" == "linux-wallpaperengine" ]] \
            || [[ "$arg0" == */linux-wallpaperengine ]] \
            || [[ "$arg1" == */linux-wallpaperengine ]] \
            || [[ "$arg1" == "linux-wallpaperengine" && ( "$arg0" == */sh || "$arg0" == */bash || "$arg0" == "sh" || "$arg0" == "bash" ) ]]; then
            printf '%s\n' "$pid"
            continue
        fi

        # Catch CEF subprocesses that rewrite argv[0] (e.g., /proc/self/exe)
        if [[ "$arg0" == "/proc/self/exe" ]] && [[ -L "$proc_dir/exe" ]]; then
            exe="$(readlink "$proc_dir/exe" 2>/dev/null || true)"
            if [[ "$exe" == *"/opt/linux-wallpaperengine/"* ]]; then
                printf '%s\n' "$pid"
            fi
        fi
    done
}

PIDS="$(find_pids)"
if [[ -z "$PIDS" ]]; then
    exit 0
fi

# Wake any SIGSTOPped process so SIGTERM is delivered immediately
# shellcheck disable=SC2086
kill -CONT $PIDS 2>/dev/null || true
# Graceful stop triggers WallpaperApplication::signal(SIGTERM) -> cleanup() + CefShutdown()
# shellcheck disable=SC2086
kill -TERM $PIDS 2>/dev/null || true

# Poll up to 2.0s for clean teardown (Wayland surface, EGL/OpenGL, VRAM, PipeWire, CEF)
for _ in $(seq 1 20); do
    sleep 0.1
    PIDS="$(find_pids)"
    if [[ -z "$PIDS" ]]; then
        exit 0
    fi
done

# Last-resort fallback only if still alive after 2 seconds
# shellcheck disable=SC2086
kill -KILL $PIDS 2>/dev/null || true
sleep 0.1
exit 0
