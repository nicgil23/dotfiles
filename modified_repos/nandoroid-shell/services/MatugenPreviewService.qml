pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

/**
 * Memoized Matugen scheme preview provider backed by scripts/colors/matugen_cached.sh preview-all.
 * Preserves disk cache + instant in-memory lookup (zero repeated 8x matugen dry-runs).
 */
Singleton {
    id: root

    readonly property var matugenSchemes: [
        { id: "scheme-content",     name: "Content",     colors: [] },
        { id: "scheme-expressive",  name: "Expressive",  colors: [] },
        { id: "scheme-fidelity",    name: "Fidelity",    colors: [] },
        { id: "scheme-fruit-salad", name: "Fruit Salad", colors: [] },
        { id: "scheme-monochrome",  name: "Monochrome",  colors: [] },
        { id: "scheme-neutral",     name: "Neutral",     colors: [] },
        { id: "scheme-rainbow",     name: "Rainbow",     colors: [] },
        { id: "scheme-tonal-spot",  name: "Tonal Spot",  colors: [] }
    ]

    // Built directly from Wallpapers.basicThemes (avoids missing apply_theme.py dependency)
    readonly property var basicColors: {
        const list = Wallpapers.basicThemes || [];
        return list.map(t => {
            const raw = (t.file || "").replace(/\.json$/i, "");
            const lower = raw.toLowerCase();
            const isDark = !(lower.includes("latte") || lower.includes("_light") || lower.includes("mercury") || lower.includes("github"));
            const name = raw.replace(/_/g, " ").replace(/\b\w/g, c => c.toUpperCase());
            return {
                name: name,
                file: t.file,
                colors: t.colors || [],
                isDark: isDark
            };
        });
    }

    property var previews: ({})
    property var _memCache: ({})
    property string desktopSourceHex: ""
    property bool loading: previewProc.running

    readonly property string matugenCachedScript: Quickshell.shellPath("scripts/colors/matugen_cached.sh")

    function _activePreviewPath() {
        if (!Config.ready || !Config.options.appearance || !Config.options.appearance.background) return "";
        let path = Config.options.appearance.background.wallpaperPath;
        if (WallpaperEngineService.active) path = WallpaperEngineService.screenshotPath;
        else if (MpvpaperService.active) path = MpvpaperService.framePath;
        if (!path) return "";
        return path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString();
    }

    Process {
        id: previewProc
        property string cacheKey: ""
        property string mode: "dark"
        property string filePath: ""
        command: [root.matugenCachedScript, "preview-all", mode, filePath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const txt = this.text.trim();
                    if (!txt) return;
                    const data = JSON.parse(txt);
                    const hex = data.sourceHex || "";
                    const schemes = data.schemes || {};
                    let next = Object.assign({}, root.previews);
                    for (const id in schemes) {
                        next["desktop_" + id] = schemes[id];
                    }
                    root._memCache[previewProc.cacheKey] = { hex: hex, map: next };
                    root.desktopSourceHex = hex;
                    root.previews = next;
                } catch (e) {
                    console.warn("[MatugenPreview] parse error:", e);
                }
            }
        }
    }

    function refreshPreviews() {
        if (!Config.ready || WallpaperEngineService.isApplying) return;
        const cleanPath = root._activePreviewPath();
        if (!cleanPath) return;
        const mode = Config.options.appearance.background.darkmode ? "dark" : "light";
        const key = mode + "|" + cleanPath;
        const cached = root._memCache[key];
        if (cached) {
            root.desktopSourceHex = cached.hex;
            root.previews = cached.map;
            return;
        }
        if (previewProc.running) {
            if (previewProc.cacheKey === key) return;
            previewProc.running = false;
            Qt.callLater(() => {
                previewProc.cacheKey = key;
                previewProc.mode = mode;
                previewProc.filePath = cleanPath;
                previewProc.running = true;
            });
            return;
        }
        previewProc.cacheKey = key;
        previewProc.mode = mode;
        previewProc.filePath = cleanPath;
        previewProc.running = true;
    }

    Timer {
        id: initTimer
        interval: 600
        repeat: false
        running: true
        onTriggered: refreshPreviews()
    }

    property bool currentDarkMode: Appearance.m3colors.darkmode
    onCurrentDarkModeChanged: refreshPreviews()

    Connections {
        target: Config.ready ? Config.options.appearance.background : null
        function onWallpaperPathChanged() { refreshPreviews() }
    }
    Connections {
        target: WallpaperEngineService
        function onScreenshotVersionChanged() { refreshPreviews() }
    }
}
