pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

/**
 * VersionService.qml
 * Reads install_state.json via FileView (no python3 spawns) and caches
 * git version/update checks for 24h in ~/.cache/nandoroid/version_check.json.
 */
Singleton {
    id: root

    property string version: "1.5.X"
    property bool updateAvailable: false

    readonly property string _statePath: Directories.shellConfig + "/install_state.json"
    readonly property string _cachePath: Directories.genericCache + "/nandoroid/version_check.json"
    readonly property real _cacheTtlMs: 24 * 60 * 60 * 1000

    property string _installDir: ""
    property string _channel: "stable"
    property bool _stateLoaded: false
    property bool _cacheLoaded: false
    property var _cachedData: null

    function _saveCache(ver, updAvail, channel) {
        const payload = JSON.stringify({
            checkedAt: Date.now(),
            version: ver,
            updateAvailable: updAvail,
            channel: channel
        });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._cachePath
        ]);
    }

    function _maybeCheck() {
        if (!root._stateLoaded || !root._cacheLoaded) return;
        if (root._installDir === "") return;

        if (root._cachedData && root._cachedData.channel === root._channel) {
            const age = Date.now() - (Number(root._cachedData.checkedAt) || 0);
            if (age >= 0 && age < root._cacheTtlMs) {
                if (root._cachedData.version) root.version = String(root._cachedData.version);
                root.updateAvailable = root._cachedData.updateAvailable === true;
                return;
            }
        }

        if (!checkProc.running) {
            checkProc.running = true;
        }
    }

    FileView {
        id: installStateFile
        path: "file://" + root._statePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed) {
                    root._installDir = String(parsed.install_dir || "");
                    root._channel = String(parsed.channel || "stable");
                }
            } catch (e) {}
            root._stateLoaded = true;
            root._maybeCheck();
        }
        onLoadFailed: () => {
            root._stateLoaded = true;
            root._maybeCheck();
        }
    }

    FileView {
        id: versionCacheFile
        path: "file://" + root._cachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    root._cachedData = parsed;
                    if (parsed.version) root.version = String(parsed.version);
                    root.updateAvailable = parsed.updateAvailable === true;
                }
            } catch (e) {}
            root._cacheLoaded = true;
            root._maybeCheck();
        }
        onLoadFailed: () => {
            root._cacheLoaded = true;
            root._maybeCheck();
        }
    }

    Process {
        id: checkProc
        command: [
            "bash", "-c",
            `d="$1"; c="$2"
             cd "$d" || { echo "1.5.X|up-to-date"; exit 0; }
             v=$(git describe --tags --always 2>/dev/null || echo "1.5.X")
             [ -z "$v" ] || [ "$v" = "unknown" ] && v="1.5.X"
             upd="up-to-date"
             if [ "$c" = "stable" ]; then
                 if git fetch --tags >/dev/null 2>&1; then
                     LATEST=$(git describe --tags $(git rev-list --tags --max-count=1 2>/dev/null) 2>/dev/null)
                     if [ -n "$LATEST" ]; then
                         TC=$(git rev-list -n 1 "$LATEST" 2>/dev/null)
                         [ -n "$TC" ] && [ "$(git rev-parse HEAD)" != "$TC" ] && upd="available"
                     fi
                 fi
             else
                 if git fetch origin main >/dev/null 2>&1; then
                     REMOTE=$(git rev-parse origin/main 2>/dev/null)
                     [ -n "$REMOTE" ] && [ "$(git rev-parse HEAD)" != "$REMOTE" ] && upd="available"
                 fi
             fi
             echo "$v|$upd"`,
            "vercheck",
            root._installDir,
            root._channel
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                const ver = (parts[0] && parts[0] !== "unknown") ? parts[0].trim() : "1.5.X";
                const avail = (parts[1] || "").trim() === "available";
                root.version = ver;
                root.updateAvailable = avail;
                root._saveCache(ver, avail, root._channel);
            }
        }
    }
}
