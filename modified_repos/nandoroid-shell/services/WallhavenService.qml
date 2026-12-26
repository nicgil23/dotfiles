pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../core/functions" as Functions

/**
 * Service for interacting with Wallhaven API.
 * Includes in-memory LRU search cache (15m TTL) and downloaded ID memoization.
 */
Singleton {
    id: root

    property string wallpaperDir: Functions.FileUtils.trimFileProtocol(Directories.pictures) + "/wallpapers/downloads"
    readonly property string nandoroidIcon: Quickshell.shellPath("assets/icons/NAnDoroid.svg")
    readonly property alias results: wallhavenModel
    property bool loading: false
    property string lastQuery: ""
    property int totalResults: 0
    property int currentPage: 1
    property string errorMessage: ""

    readonly property int cacheTtlMs: 15 * 60 * 1000
    readonly property int maxCacheEntries: 25
    property var _searchCache: ({})
    property var _cacheOrder: []
    property var _downloadedIds: ({})

    ListModel {
        id: wallhavenModel
    }

    signal searchFinished()

    function _storeCache(key, items, total) {
        const idx = _cacheOrder.indexOf(key);
        if (idx !== -1) _cacheOrder.splice(idx, 1);
        _cacheOrder.push(key);
        _searchCache[key] = { ts: Date.now(), items: items, total: total };
        while (_cacheOrder.length > maxCacheEntries) {
            const oldest = _cacheOrder.shift();
            delete _searchCache[oldest];
        }
    }

    function _applyItems(items, total, page) {
        if (page === 1) wallhavenModel.clear();
        for (let i = 0; i < items.length; i++) {
            wallhavenModel.append(items[i]);
        }
        root.totalResults = total;
    }

    function search(query, isMoreLikeThis = false, page = 1, forceRefresh = false) {
        const cacheKey = `${query}|${isMoreLikeThis}|${page}`;
        const allowCache = !forceRefresh && !(query === "" && !isMoreLikeThis && forceRefresh);
        if (allowCache && _searchCache[cacheKey]) {
            const entry = _searchCache[cacheKey];
            if ((Date.now() - entry.ts) < cacheTtlMs) {
                root.lastQuery = query;
                root.currentPage = page;
                root.errorMessage = "";
                root.loading = false;
                root._applyItems(entry.items, entry.total, page);
                root.searchFinished();
                return;
            }
        }

        root.loading = true;
        root.lastQuery = query;
        root.currentPage = page;
        root.errorMessage = "";

        if (page === 1) {
            wallhavenModel.clear();
        }

        let sorting = (query === "" && !isMoreLikeThis) ? "random" : "relevance";
        let url = "https://wallhaven.cc/api/v1/search?purity=100&sorting=" + sorting + "&page=" + page;

        if (isMoreLikeThis) {
            url += "&q=like:" + query;
        } else if (query !== "") {
            const safeQuery = query + " -people -portrait";
            url += "&q=" + encodeURIComponent(safeQuery);
        } else {
            url += "&categories=110";
        }

        const xhr = new XMLHttpRequest();
        xhr.open("GET", url);
        xhr.setRequestHeader("User-Agent", "NAnDoroid/1.0 (Linux; quickshell)");
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.loading = false;
                if (xhr.status === 200) {
                    try {
                        const response = JSON.parse(xhr.responseText);
                        if (response.data && Array.isArray(response.data)) {
                            const newItems = response.data.map(item => ({
                                "id": item.id || "",
                                "preview": (item.thumbs ? (item.thumbs.large || item.thumbs.original || item.thumbs.small) : ""),
                                "full": item.path || "",
                                "resolution": (item.dimension_x && item.dimension_y) ? (item.dimension_x + "x" + item.dimension_y) : "Unknown",
                                "file_type": item.file_type || "image/jpeg"
                            }));

                            const total = response.meta ? response.meta.total : newItems.length;
                            root._storeCache(cacheKey, newItems, total);
                            root._applyItems(newItems, total, page);
                        }
                    } catch (e) {
                        console.error("[Wallhaven] Parse error:", e);
                        root.errorMessage = "Failed to parse response";
                    }
                } else if (xhr.status === 429) {
                    root.errorMessage = "Too many requests. Please wait...";
                } else {
                    root.errorMessage = "Server error (" + xhr.status + ")";
                }
                root.searchFinished();
            }
        };
        xhr.onerror = function() {
            root.loading = false;
            root.errorMessage = "Network error. Check connection.";
            root.searchFinished();
        };
        xhr.send();
    }

    function _applyOrNotifyExisting(fullPath, fileName, apply) {
        if (apply) {
            if (GlobalStates.wallpaperSelectorTarget === "desktop") {
                Wallpapers.select("file://" + fullPath);
            } else {
                Wallpapers.selectForLockscreen("file://" + fullPath);
            }
            root.sendNotification("Wallhaven", "Already exists. Applied!");
        } else {
            root.sendNotification("Wallhaven", "Already downloaded: " + fileName);
        }
    }

    function download(url, id, fileType, apply = false) {
        const ext = fileType === "image/png" ? "png" : "jpg";
        const fileName = "wallhaven-" + id + "." + ext;
        const fullPath = root.wallpaperDir + "/" + fileName;

        if (root._downloadedIds[fileName]) {
            root._applyOrNotifyExisting(fullPath, fileName, apply);
            return;
        }

        Quickshell.execDetached(["mkdir", "-p", root.wallpaperDir]);

        const checkProc = createProcess.createObject(null, {
            command: ["sh", "-c", 'if [ -s "$1" ]; then exit 0; else exit 1; fi', "sh", fullPath]
        });

        checkProc.exited.connect((exitCode) => {
            if (exitCode === 0) {
                root._downloadedIds[fileName] = true;
                root._applyOrNotifyExisting(fullPath, fileName, apply);
                checkProc.destroy();
            } else {
                checkProc.destroy();
                if (apply) {
                    const p = createProcess.createObject(null, {
                        command: ["sh", "-c", 'curl -L "$1" -o "$2"', "sh", url, fullPath]
                    });
                    p.exited.connect((dlCode) => {
                        if (dlCode === 0) {
                            root._downloadedIds[fileName] = true;
                            if (GlobalStates.wallpaperSelectorTarget === "desktop") {
                                Wallpapers.select("file://" + fullPath);
                            } else {
                                Wallpapers.selectForLockscreen("file://" + fullPath);
                            }
                            root.sendNotification("Wallhaven", "Wallpaper applied successfully!");
                        } else {
                            root.sendNotification("Wallhaven", "Download failed.");
                        }
                        p.destroy();
                    });
                    p.running = true;
                } else {
                    const p = createProcess.createObject(null, {
                        command: [
                            "sh", "-c",
                            'curl -L "$1" -o "$2" && notify-send -a "NAnDoroid" -i "$3" -- "Wallhaven" "Downloaded: $4"',
                            "sh", url, fullPath, root.nandoroidIcon, fileName
                        ]
                    });
                    p.exited.connect((dlCode) => {
                        if (dlCode === 0) root._downloadedIds[fileName] = true;
                        p.destroy();
                    });
                    p.running = true;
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
