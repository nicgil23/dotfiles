import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "."
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io

/**
 * Wallpaper & Style settings page.
 * Phase 1: Wallpaper Management (Refactored)
 */
Flickable {
    id: root
    anchors.fill: parent
    contentHeight: mainCol.implicitHeight + (48 * Appearance.effectiveScale)
    clip: true
    
    property bool isOnboarding: false
    
    ScrollBar.vertical: StyledScrollBar {}

    SequentialAnimation {
        id: highlightAnim
        property var target: null
        NumberAnimation { target: highlightAnim.target; property: "opacity"; from: 1; to: 0.3; duration: 200 }
        NumberAnimation { target: highlightAnim.target; property: "opacity"; from: 0.3; to: 1; duration: 400 }
    }

    readonly property var matugenSchemes: [
        { id: "scheme-content",      name: "Content",      colors: [] },
        { id: "scheme-expressive",   name: "Expressive",   colors: [] },
        { id: "scheme-fidelity",     name: "Fidelity",     colors: [] },
        { id: "scheme-fruit-salad",  name: "Fruit Salad",  colors: [] },
        { id: "scheme-monochrome",   name: "Monochrome",   colors: [] },
        { id: "scheme-neutral",      name: "Neutral",      colors: [] },
        { id: "scheme-rainbow",      name: "Rainbow",      colors: [] },
        { id: "scheme-tonal-spot",   name: "Tonal Spot",   colors: [] }
    ]

    readonly property var basicColors: [
        { name: "Angel", file: "angel.json", colors: ["#5682A3", "#3D5A80", "#E0FBFC"] },
        { name: "Angel Light", file: "angel_light.json", colors: ["#5682A3", "#3D5A80", "#E0FBFC"] },
        { name: "Ayu", file: "ayu.json", colors: ["#ffb454", "#39bae6", "#f07178"] },
        { name: "Cobalt2", file: "cobalt2.json", colors: ["#ffc600", "#193549", "#0088ff"] },
        { name: "Cursor", file: "cursor.json", colors: ["#2DD5B7", "#D2689C", "#549e6a"] },
        { name: "Dracula", file: "dracula.json", colors: ["#bd93f9", "#50fa7b", "#8be9fd"] },
        { name: "Flexoki", file: "flexoki.json", colors: ["#ceb3a2", "#879a87", "#313131"] },
        { name: "Frappe", file: "frappe.json", colors: ["#ca9ee6", "#f2d5cf", "#eebebe"] },
        { name: "Github", file: "github.json", colors: ["#d73a49", "#0366d6", "#28a745"] },
        { name: "Gruvbox", file: "gruvbox.json", colors: ["#fab387", "#f9e2af", "#f5e0dc"] },
        { name: "Kanagawa", file: "kanagawa.json", colors: ["#7e9cd8", "#7fb4ca", "#957fb8"] },
        { name: "Latte", file: "latte.json", colors: ["#8839ef", "#4c4f69", "#d20f39"] },
        { name: "Macchiato", file: "macchiato.json", colors: ["#c6a0f6", "#f4dbd6", "#f0c6c6"] },
        { name: "Material Ocean", file: "material_ocean.json", colors: ["#89ddff", "#c792ea", "#f07178"] },
        { name: "Matrix", file: "matrix.json", colors: ["#00FF41", "#008F11", "#003B00"] },
        { name: "Mercury", file: "mercury.json", colors: ["#E0E0E0", "#9E9E9E", "#424242"] },
        { name: "Mocha", file: "mocha.json", colors: ["#cba6f7", "#f5e0dc", "#f2cdcd"] },
        { name: "Nord", file: "nord.json", colors: ["#88c0d0", "#81a1c1", "#b48ead"] },
        { name: "Open Code", file: "open_code.json", colors: ["#2DD5B7", "#D2689C", "#549e6a"] },
        { name: "Orng", file: "orng.json", colors: ["#FF9500", "#FFCC00", "#FF3B30"] },
        { name: "Osaka Jade", file: "osaka_jade.json", colors: ["#00A676", "#04471C", "#A3E4D7"] },
        { name: "Rose Pine", file: "rose_pine.json", colors: ["#c4a7e7", "#eb6f92", "#31748f"] },
        { name: "Sakura", file: "sakura.json", colors: ["#d4869c", "#c9a0a0", "#8faa8f"] },
        { name: "Samurai", file: "samurai.json", colors: ["#c41e3a", "#8b8589", "#d4af37"] },
        { name: "Synthwave84", file: "synthwave84.json", colors: ["#36f9f6", "#ff7edb", "#b084eb"] },
        { name: "Vercel", file: "vercel.json", colors: ["#0070F3", "#52A8FF", "#8E4EC6"] },
        { name: "Vesper", file: "vesper.json", colors: ["#FFC799", "#99FFE4", "#A0A0A0"] },
        { name: "Zen Burn", file: "zen_burn.json", colors: ["#8cd0d3", "#dc8cc3", "#93e0e3"] },
        { name: "Zen Garden", file: "zen_garden.json", colors: ["#7a9a7a", "#9a9080", "#8a9aa0"] }
    ]

    property var matugenPreviews: ({})
    property var _previewMemCache: ({})
    property string desktopSourceHex: ""
    readonly property string matugenCachedScript: Quickshell.shellPath("scripts/colors/matugen_cached.sh")

    function sendNotification(title, body) {
        const iconPath = Quickshell.shellPath("assets/icons/NAnDoroid.svg");
        const cmd = [
            "notify-send",
            "-a", "NAnDoroid",
            "-i", iconPath,
            title,
            body
        ];
        Quickshell.execDetached(cmd);
    }

    function applyPreviewResult(data) {
        if (!data) return;
        if (data.sourceHex && typeof data.sourceHex === "string") {
            root.desktopSourceHex = data.sourceHex;
        }
        if (data.schemes && typeof data.schemes === "object") {
            let newPreviews = {};
            for (const schemeId in data.schemes) {
                if (data.schemes.hasOwnProperty(schemeId)) {
                    newPreviews["desktop_" + schemeId] = data.schemes[schemeId];
                }
            }
            root.matugenPreviews = newPreviews;
        }
    }

    Process {
        id: previewMatugen
        property string currentMode: "dark"
        property string currentPath: ""
        property string currentCacheKey: ""
        command: [root.matugenCachedScript, "preview-all", currentMode, currentPath]

        stderr: StdioCollector {
            onStreamFinished: {
                if (this.text.length > 50 && (this.text.includes("Failed to generate base16 color schemes") || this.text.includes("Invalid PNG signature"))) {
                    root.sendNotification("Preview Error", "Failed to generate preview for this wallpaper.");
                }
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const rawText = this.text.trim();
                    if (rawText === "") return;
                    const data = JSON.parse(rawText);
                    if (previewMatugen.currentCacheKey !== "") {
                        root._previewMemCache[previewMatugen.currentCacheKey] = data;
                    }
                    root.applyPreviewResult(data);
                } catch(e) {
                    console.error("[WallpaperStyleSettings] Failed to parse cached previews:", e);
                }
            }
        }
    }

    function refreshPreviews() {
        if (!Config.ready || !Config.options.lock || !Config.options.appearance || WallpaperEngineService.isApplying) return;
        let path = Config.options.appearance && Config.options.appearance.background ? Config.options.appearance.background.wallpaperPath : "";
        if (WallpaperEngineService.active) {
            path = WallpaperEngineService.screenshotPath;
        }
        if (!path) return;

        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString();
        if (cleanPath === "") return;

        const mode = Config.options.appearance.background.darkmode ? "dark" : "light";
        const key = cleanPath + "|" + mode;

        if (root._previewMemCache[key]) {
            root.applyPreviewResult(root._previewMemCache[key]);
            return;
        }

        previewMatugen.running = false;
        previewMatugen.currentMode = mode;
        previewMatugen.currentPath = cleanPath;
        previewMatugen.currentCacheKey = key;
        previewMatugen.running = true;
    }

    Timer {
        id: initTimer
        interval: 500
        repeat: false
        running: true
        onTriggered: refreshPreviews()
    }

    // Watch darkmode via Appearance.m3colors.darkmode (proper QML signal)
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


    IpcHandler {
        target: "settings_wallpaper"
        function test() {
        }
    }

    ColumnLayout {
        id: mainCol
        width: parent.width - (24 * Appearance.effectiveScale)
        spacing: 32 * Appearance.effectiveScale
        anchors.margins: 4 * Appearance.effectiveScale
        visible: Config.ready
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 250 } }

        // RESET LOGS ON LOAD

        // ── Header ──
        ColumnLayout {
            spacing: 4 * Appearance.effectiveScale
            visible: !root.isOnboarding
            StyledText {
                text: "Style"
                font.pixelSize: Appearance.font.pixelSize.huge
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                text: "Personalize your desktop and lock screen."
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colSubtext
            }
        }

        // ── Wallpaper Style Options Group ──
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4 * Appearance.effectiveScale // Tight gap like in Clock section

            SegmentedWrapper {
                Layout.fillWidth: true
                implicitHeight: syncToggleRow.implicitHeight + (40 * Appearance.effectiveScale)
                orientation: Qt.Vertical
                maxRadius: 20 * Appearance.effectiveScale
                color: Appearance.m3colors.m3surfaceContainerHigh
                
                RowLayout {
                    id: syncToggleRow
                    anchors.fill: parent; anchors.margins: 16 * Appearance.effectiveScale
                    spacing: 20 * Appearance.effectiveScale

                    RowLayout {
                        spacing: 16 * Appearance.effectiveScale
                        Layout.preferredWidth: 70 * Appearance.effectiveScale
                        MaterialSymbol {
                            text: "sync"
                            iconSize: 24 * Appearance.effectiveScale
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: "Use same wallpaper for lock screen"
                            color: Appearance.colors.colOnLayer1
                            Layout.fillWidth: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    AndroidToggle {
                        id: syncToggle
                        checked: Config.ready && (Config.options.lock ? !Config.options.lock.useSeparateWallpaper : false)
                        onToggled: {
                            if (Config.ready && Config.options.lock) {
                                const current = Config.options.lock.useSeparateWallpaper
                                Config.options.lock.useSeparateWallpaper = !current
                                if (current) { // Was true (separate), now false (synced)
                                    // If Live Wallpaper is active, sync with the sharp screenshot instead of thumbnail
                                    let targetPath = Config.options.appearance.background.wallpaperPath;
                                    if (WallpaperEngineService.active) {
                                        targetPath = "file://" + WallpaperEngineService.screenshotPath;
                                    }
                                    Wallpapers.selectForLockscreen(targetPath)
                                }
                            }
                        }
                    }
                }
            }
            
            // ── Wallpaper Auto-Cycle ──
            WsWallpaperCycle {
                Layout.fillWidth: true
                visible: !root.isOnboarding
            }

            // ── Wallpaper Transition ──
            WsWallpaperTransition {
                Layout.fillWidth: true
            }
        }

        // ── Wallpaper Previews ──
        RowLayout {
            id: previewRow
            Layout.fillWidth: true
            spacing: 12 * Appearance.effectiveScale

            property string selection: "desktop"

                WallpaperPreview {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: "Desktop wallpaper"
                    source: {
                        if (WallpaperEngineService.active) return "file://" + WallpaperEngineService.screenshotPath + "?v=" + WallpaperEngineService.screenshotVersion;
                        return (Config.ready && Config.options.appearance && Config.options.appearance.background) ? Config.options.appearance.background.wallpaperPath : "";
                    }
                    showCheckmark: false
                    clickable: true
                    onClicked: {
                        GlobalStates.wallpaperSelectorTarget = "desktop";
                        GlobalStates.wallpaperSelectorOpen = true;
                    }
                }

                WallpaperPreview {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: "Lock screen wallpaper"
                    source: {
                        if (!Config.ready || !Config.options.lock) return "";
                        if (!Config.options.lock.useSeparateWallpaper) {
                            if (WallpaperEngineService.active) return "file://" + WallpaperEngineService.screenshotPath + "?v=" + WallpaperEngineService.screenshotVersion;
                            return (Config.options.appearance && Config.options.appearance.background ? Config.options.appearance.background.wallpaperPath : "");
                        }
                        return Config.options.lock.wallpaperPath;
                    }
                     showCheckmark: Config.ready && (Config.options.lock ? !Config.options.lock.useSeparateWallpaper : false)
                     clickable: Config.ready && (Config.options.lock ? Config.options.lock.useSeparateWallpaper : true)
                     onClicked: {
                         GlobalStates.wallpaperSelectorTarget = "lock";
                         GlobalStates.wallpaperSelectorOpen = true;
                     }
                }
        }

        // ── Theme Section ──
        WsThemeColor { Layout.fillWidth: true }

        // ── Launcher Settings Section ──
        WsLauncher { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Dock Settings Section ──
        WsDock { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Overview Settings Section ──
        WsOverview { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Visualizer Section ──
        WsCava { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Lockscreen Section ──
        WsLockscreen { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Overlay Section (Notification Center / Quick Settings) ──
        WsOverlay { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Status Bar Section ──
        WsStatusBar { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Screen Decor Section ──
        WsScreenDecor { Layout.fillWidth: true; visible: !root.isOnboarding }

        // ── Typography Section ──
        WsTypography { Layout.fillWidth: true; visible: !root.isOnboarding }

        Item { Layout.fillHeight: true; Layout.preferredHeight: 32 * Appearance.effectiveScale }
    }
}
