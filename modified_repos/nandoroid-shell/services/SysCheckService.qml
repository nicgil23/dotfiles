pragma Singleton

import "../core"
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * SysCheckService.qml
 * Centralized dependency management service.
 * Parses data/dependencies.json in QML (0 jq forks) and caches check results
 * in ~/.cache/nandoroid/syscheck.json invalidated by /var/lib/pacman/local mtime.
 */
Singleton {
    id: root

    property int missingCount: 0
    property bool isReady: missingCount === 0
    property bool isChecking: false

    // [{name, description, installed, category}]
    property var dependencyData: []

    readonly property var _categories: ["core", "services", "utilities", "theming", "fonts", "livewallpaper", "optional"]
    readonly property string _cachePath: Directories.genericCache + "/nandoroid/syscheck.json"

    property var _depsJson: null
    property string _cachedPacmanMtime: ""
    property bool _depsLoaded: false
    property bool _cacheLoaded: false
    property bool _pendingForce: false
    property bool _pendingCheck: false

    function _saveCache(mtime, depData, missing) {
        const payload = JSON.stringify({ pacmanMtime: mtime, dependencyData: depData, missingCount: missing });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._cachePath
        ]);
    }

    function check(force = false) {
        if (isChecking) return;
        if (!root._depsLoaded || !root._cacheLoaded) {
            root._pendingCheck = true;
            if (force) root._pendingForce = true;
            return;
        }
        if (!root._depsJson) return;

        // Deduplicate unique commands across all categories
        const cmdSet = {};
        const uniqueCmds = [];
        for (let ci = 0; ci < _categories.length; ci++) {
            const list = root._depsJson[_categories[ci]];
            if (!Array.isArray(list)) continue;
            for (let i = 0; i < list.length; i++) {
                const cmd = list[i] && list[i].command ? String(list[i].command) : "";
                if (cmd !== "" && !cmdSet[cmd]) {
                    cmdSet[cmd] = true;
                    uniqueCmds.push(cmd);
                }
            }
        }

        const useForce = force || root._pendingForce || root.dependencyData.length === 0;
        root._pendingForce = false;
        root.isChecking = true;

        const script = [
            'CACHED_MTIME="$1"',
            'FORCE="$2"',
            'shift 2',
            'CUR_MTIME=$(stat -c "%Y" /var/lib/pacman/local 2>/dev/null || echo 0)',
            'if [ "$FORCE" != "1" ] && [ -n "$CACHED_MTIME" ] && [ "$CUR_MTIME" = "$CACHED_MTIME" ]; then',
            '  echo "CACHED_OK"',
            '  exit 0',
            'fi',
            'echo "MTIME $CUR_MTIME"',
            'for cmd in "$@"; do',
            '  if command -v "$cmd" >/dev/null 2>&1 || [ -f "$cmd" ] || [ -f "$HOME/.local/bin/$cmd" ] || [ -f "$HOME/.cargo/bin/$cmd" ] || [ -f "$HOME/.spicetify/$cmd" ] || [ -f "/var/lib/flatpak/exports/bin/$cmd" ] || [ -f "$HOME/.local/share/flatpak/exports/bin/$cmd" ]; then',
            '    echo "CMD|$cmd|1"',
            '  else',
            '    echo "CMD|$cmd|0"',
            '  fi',
            'done'
        ].join("\n");

        checkProcess.command = ["sh", "-c", script, "sh", root._cachedPacmanMtime, useForce ? "1" : "0", ...uniqueCmds];
        checkProcess.running = true;
    }

    function cancel() {
        checkProcess.running = false;
        root.isChecking = false;
        root._pendingCheck = false;
    }

    function _maybeStartPending() {
        if (root._depsLoaded && root._cacheLoaded && root._pendingCheck) {
            root._pendingCheck = false;
            root.check(root._pendingForce);
        }
    }

    FileView {
        id: depsFile
        path: Quickshell.shellPath("data/dependencies.json")
        onLoaded: {
            try {
                root._depsJson = JSON.parse(text());
            } catch (e) {
                console.error("[SysCheck] Failed to parse dependencies.json:", e);
                root._depsJson = null;
            }
            root._depsLoaded = true;
            root._maybeStartPending();
        }
        onLoadFailed: () => {
            root._depsLoaded = true;
            root._maybeStartPending();
        }
    }

    FileView {
        id: cacheFile
        path: "file://" + root._cachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && Array.isArray(parsed.dependencyData)) {
                    root._cachedPacmanMtime = String(parsed.pacmanMtime || "");
                    root.dependencyData = parsed.dependencyData;
                    root.missingCount = Number(parsed.missingCount) || 0;
                }
            } catch (e) {}
            root._cacheLoaded = true;
            root._maybeStartPending();
        }
        onLoadFailed: () => {
            root._cacheLoaded = true;
            root._maybeStartPending();
        }
    }

    Component.onCompleted: {
        root._pendingCheck = true;
        root._maybeStartPending();
    }

    Process {
        id: checkProcess
        command: []

        stdout: StdioCollector {
            onStreamFinished: {
                const out = this.text.trim();
                if (out === "CACHED_OK") {
                    root.isChecking = false;
                    return;
                }

                let mtime = "";
                const statusByCmd = {};
                const lines = out.split("\n");
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim();
                    if (line.startsWith("MTIME ")) {
                        mtime = line.substring(6).trim();
                    } else if (line.startsWith("CMD|")) {
                        const parts = line.split("|");
                        if (parts.length >= 3) {
                            statusByCmd[parts[1]] = (parts[2] === "1");
                        }
                    }
                }

                const newData = [];
                let missing = 0;
                for (let ci = 0; ci < root._categories.length; ci++) {
                    const category = root._categories[ci];
                    const list = root._depsJson ? root._depsJson[category] : null;
                    if (!Array.isArray(list)) continue;
                    for (let i = 0; i < list.length; i++) {
                        const item = list[i];
                        if (!item) continue;
                        const isInstalled = statusByCmd[String(item.command || "")] === true;
                        if (!isInstalled && (category === "core" || category === "services" || category === "fonts")) {
                            missing++;
                        }
                        newData.push({
                            name: String(item.name || ""),
                            description: String(item.description || ""),
                            installed: isInstalled,
                            category: category
                        });
                    }
                }

                root._cachedPacmanMtime = mtime;
                root.dependencyData = newData;
                root.missingCount = missing;
                root._saveCache(mtime, newData, missing);
                root.isChecking = false;
            }
        }
    }
}
