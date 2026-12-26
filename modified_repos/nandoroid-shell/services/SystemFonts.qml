pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    property var all: ["Default"]
    property var mono: ["Default"]

    // Single compiled regex combining all excluded symbol/icon/emoji font patterns
    readonly property var excludedRegex: /symbol|emoji|wingding|webding|dingbat|awesome|octicons|icomoon|material icons|math|^(mtx|d050000l|z003|symbola|zapf dingbats|lastresort|marlett|monotype sorts|mt extra|bookshelf symbol)$/i

    function filterFonts(list) {
        return list.filter(name => !root.excludedRegex.test(name));
    }

    function cleanPath(p) {
        let s = p.toString();
        if (s.indexOf("file://") === 0) return s.substring(7);
        return s;
    }

    readonly property string cacheDir: cleanPath(Directories.home) + "/.cache/nandoroid"
    readonly property string cachePath: cacheDir + "/fonts.json"

    // Regenerate fonts.json atomically only when missing or older than fontconfig caches
    function fetchAndCache(force = false) {
        const script = [
            'CACHE_DIR="$1"',
            'CACHE_PATH="$2"',
            'FORCE="$3"',
            'mkdir -p "$CACHE_DIR"',
            'if [ "$FORCE" != "1" ] && [ -s "$CACHE_PATH" ]; then',
            '  NEWER=$(find /var/cache/fontconfig "$HOME/.cache/fontconfig" -type f -newer "$CACHE_PATH" 2>/dev/null | head -n 1)',
            '  if [ -z "$NEWER" ]; then exit 0; fi',
            'fi',
            'ALL_JSON=$(fc-list : family | cut -d, -f1 | sort -u | jq -R . | jq -s .)',
            'MONO_JSON=$(fc-list :spacing=mono family | cut -d, -f1 | sort -u | jq -R . | jq -s .)',
            'TMP="${CACHE_PATH}.tmp.$$"',
            'printf \'{"all":%s,"mono":%s}\\n\' "$ALL_JSON" "$MONO_JSON" > "$TMP" && mv -f "$TMP" "$CACHE_PATH" || rm -f "$TMP"'
        ].join("\n");
        Quickshell.execDetached(["sh", "-c", script, "sh", cacheDir, cachePath, force ? "1" : "0"]);
    }

    FileView {
        id: fontsFile
        path: root.cachePath
        watchChanges: true
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (data.all && Array.isArray(data.all)) {
                    root.all = ["Default"].concat(root.filterFonts(data.all));
                }
                if (data.mono && Array.isArray(data.mono)) {
                    root.mono = ["Default"].concat(root.filterFonts(data.mono));
                }
            } catch (e) {
                console.error("[SystemFonts] Error parsing fonts.json:", e);
            }
        }
        onFileChanged: reload()
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                root.fetchAndCache(true);
            }
        }
    }

    // Only rebuild if fonts.json is missing or stale relative to fontconfig caches
    Component.onCompleted: {
        root.fetchAndCache(false);
    }
}
