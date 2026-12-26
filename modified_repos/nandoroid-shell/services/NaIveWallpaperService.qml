pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../core/functions" as Functions

/**
 * Service for interacting with na-ive wallpaper collection.
 * Persists wallpapers.json to ~/.cache/nandoroid/naive_wallpapers.json with a 24h TTL.
 */
Singleton {
    id: root

    property string wallpaperDir: Functions.FileUtils.trimFileProtocol(Directories.pictures) + "/wallpapers/downloads"
    readonly property string nandoroidIcon: Quickshell.shellPath("assets/icons/NAnDoroid.svg")
    readonly property alias results: naiveModel
    property bool loading: false
    property string errorMessage: ""

    readonly property string baseUrl: "https://raw.githubusercontent.com/na-ive/wallpapers/main/"
    readonly property string previewBaseUrl: "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/"
    readonly property string jsonUrl: "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/wallpapers.json"
    readonly property string cachePath: Directories.genericCache + "/nandoroid/naive_wallpapers.json"
    readonly property real cacheTtlMs: 24 * 60 * 60 * 1000

    property bool _diskCacheLoaded: false
    property double _lastFetchedAt: 0

    ListModel {
        id: naiveModel
    }

    signal fetchFinished()

    function _populateFromArray(response) {
        if (!Array.isArray(response)) return;
        const decorated = response.map(item => ({
            ts: Date.parse(item.mtime) || 0,
            item: item
        }));
        decorated.sort((a, b) => b.ts - a.ts);

        naiveModel.clear();
        const batch = decorated.map(d => {
            const item = d.item;
            return {
                "id": item.wallhaven_id || item.filename.split('.')[0],
                "wallhaven_id": item.wallhaven_id || "",
                "filename": item.filename,
                "preview": root.previewBaseUrl + (item.preview || item.thumbnail),
                "full": root.baseUrl + item.filename,
                "color": item.color || "#000000",
                "is_naive": true
            };
        });
        for (let i = 0; i < batch.length; i++) {
            naiveModel.append(batch[i]);
        }
    }

    function _saveDiskCache(rawArray) {
        const payload = JSON.stringify({ fetchedAt: Date.now(), items: rawArray });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root.cachePath
        ]);
    }

    FileView {
        id: naiveCacheFile
        path: "file://" + root.cachePath
        onLoaded: {
            root._diskCacheLoaded = true;
            try {
                const parsed = JSON.parse(text());
                if (parsed && Array.isArray(parsed.items) && parsed.items.length > 0) {
                    root._lastFetchedAt = Number(parsed.fetchedAt) || 0;
                    if (naiveModel.count === 0) {
                        root._populateFromArray(parsed.items);
                    }
                }
            } catch (e) {}
        }
        onLoadFailed: () => {
            root._diskCacheLoaded = true;
        }
    }

    function fetch(force = false) {
        if (!force && naiveModel.count > 0 && !root.errorMessage) {
            if (root._lastFetchedAt === 0 || (Date.now() - root._lastFetchedAt) < root.cacheTtlMs) {
                return;
            }
        }

        root.loading = true;
        root.errorMessage = "";

        const xhr = new XMLHttpRequest();
        xhr.open("GET", root.jsonUrl);
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.loading = false;
                if (xhr.status === 200) {
                    try {
                        const response = JSON.parse(xhr.responseText);
                        if (Array.isArray(response)) {
                            root._lastFetchedAt = Date.now();
                            root._populateFromArray(response);
                            root._saveDiskCache(response);
                        }
                    } catch (e) {
                        console.error("[Na-ive] Parse error:", e);
                        if (naiveModel.count === 0) root.errorMessage = "Failed to parse wallpaper list";
                    }
                } else if (naiveModel.count === 0) {
                    root.errorMessage = "Server error (" + xhr.status + ")";
                }
                root.fetchFinished();
            }
        };
        xhr.onerror = function() {
            root.loading = false;
            if (naiveModel.count === 0) root.errorMessage = "Network error. Check connection.";
            root.fetchFinished();
        };
        xhr.send();
    }

    function download(url, filename, apply = false) {
        const fullPath = root.wallpaperDir + "/" + filename;

        Quickshell.execDetached(["mkdir", "-p", root.wallpaperDir]);

        const checkProc = createProcess.createObject(null, {
            command: ["sh", "-c", 'if [ -s "$1" ] && file "$1" | grep -iqE "image|bitmap"; then exit 0; else rm -f "$1"; exit 1; fi', "sh", fullPath]
        });

        checkProc.exited.connect((exitCode) => {
            if (exitCode === 0) {
                if (apply) {
                    if (GlobalStates.wallpaperSelectorTarget === "desktop") {
                        Wallpapers.select("file://" + fullPath);
                    } else {
                        Wallpapers.selectForLockscreen("file://" + fullPath);
                    }
                    root.sendNotification("Na-ive Wallpapers", "Already exists. Applied!");
                } else {
                    root.sendNotification("Na-ive Wallpapers", "Already downloaded: " + filename);
                }
                checkProc.destroy();
            } else {
                checkProc.destroy();
                if (apply) {
                    const p = createProcess.createObject(null, {
                        command: ["sh", "-c", 'curl -s -L "$1" -o "$2" && file "$2" | grep -iqE "image|bitmap"', "sh", url, fullPath]
                    });
                    p.exited.connect((dlCode) => {
                        if (dlCode === 0) {
                            if (GlobalStates.wallpaperSelectorTarget === "desktop") {
                                Wallpapers.select("file://" + fullPath);
                            } else {
                                Wallpapers.selectForLockscreen("file://" + fullPath);
                            }
                            root.sendNotification("Na-ive Wallpapers", "Wallpaper applied successfully!");
                        } else {
                            Quickshell.execDetached(["rm", "-f", fullPath]);
                            root.sendNotification("Na-ive Wallpapers", "Download failed.");
                        }
                        p.destroy();
                    });
                    p.running = true;
                } else {
                    Quickshell.execDetached([
                        "sh", "-c",
                        'curl -s -L "$1" -o "$2" && file "$2" | grep -iqE "image|bitmap" && notify-send -a "NAnDoroid" -i "$3" -- "Na-ive Wallpapers" "Downloaded: $4" || (rm -f "$2" && notify-send -a "NAnDoroid" -i "$3" -- "Na-ive Wallpapers" "Download failed.")',
                        "sh", url, fullPath, root.nandoroidIcon, filename
                    ]);
                }
            }
        });
        checkProc.running = true;
    }

    function sendNotification(title, body) {
        Quickshell.execDetached([
            "notify-send",
            "-a", "NAnDoroid",
            "-i", root.nandoroidIcon,
            "--", title, body
        ]);
    }

    Component {
        id: createProcess
        Process {}
    }
}
