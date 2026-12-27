pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import "../core"

Singleton {
    id: root
    
    // Directory to scan for wallpapers
    property url directory: Qt.resolvedUrl(Directories.home + "/Pictures/wallpapers")
    property string searchQuery: ""
    
    readonly property list<string> imagePatterns: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"]

    property list<string> favorites: []
    property var _favoritesMap: ({})
    property var recursiveWallpapers: []
    property double lastScanTime: 0

    onFavoritesChanged: {
        let map = {};
        for (let i = 0; i < favorites.length; i++) {
            map[favorites[i].toLowerCase()] = true;
        }
        _favoritesMap = map;
    }

    readonly property var basicThemes: [
        { file: "angel.json", colors: ["#5682A3"] },
        { file: "angel_light.json", colors: ["#5682A3"] },
        { file: "ayu.json", colors: ["#ffb454"] },
        { file: "cobalt2.json", colors: ["#ffc600"] },
        { file: "cursor.json", colors: ["#2DD5B7"] },
        { file: "dracula.json", colors: ["#bd93f9"] },
        { file: "flexoki.json", colors: ["#ceb3a2"] },
        { file: "frappe.json", colors: ["#ca9ee6"] },
        { file: "github.json", colors: ["#d73a49"] },
        { file: "gruvbox.json", colors: ["#fab387"] },
        { file: "kanagawa.json", colors: ["#7e9cd8"] },
        { file: "latte.json", colors: ["#8839ef"] },
        { file: "macchiato.json", colors: ["#c6a0f6"] },
        { file: "material_ocean.json", colors: ["#89ddff"] },
        { file: "matrix.json", colors: ["#00FF41"] },
        { file: "mercury.json", colors: ["#E0E0E0"] },
        { file: "mocha.json", colors: ["#cba6f7"] },
        { file: "nord.json", colors: ["#88c0d0"] },
        { file: "open_code.json", colors: ["#2DD5B7"] },
        { file: "orng.json", colors: ["#FF9500"] },
        { file: "osaka_jade.json", colors: ["#00A676"] },
        { file: "rose_pine.json", colors: ["#c4a7e7"] },
        { file: "sakura.json", colors: ["#d4869c"] },
        { file: "samurai.json", colors: ["#c41e3a"] },
        { file: "synthwave84.json", colors: ["#36f9f6"] },
        { file: "vercel.json", colors: ["#0070F3"] },
        { file: "vesper.json", colors: ["#FFC799"] },
        { file: "zen_burn.json", colors: ["#8cd0d3"] },
        { file: "zen_garden.json", colors: ["#7a9a7a"] }
    ]

    Process {
        id: recursiveScanProc
        running: false
        command: ["bash", "-c", "WP_DIR=\"\"; if [ -d \"$HOME/Pictures/wallpapers\" ]; then WP_DIR=\"$HOME/Pictures/wallpapers\"; elif [ -d \"$HOME/Pictures/Wallpapers\" ]; then WP_DIR=\"$HOME/Pictures/Wallpapers\"; fi; if [ -n \"$WP_DIR\" ]; then find -L \"$WP_DIR\" -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.avif' -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.webm' \\) 2>/dev/null | sort -u; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                let text = this.text.trim();
                let lines = text.length > 0 ? text.split("\n") : [];
                let items = [];
                for (let i = 0; i < lines.length; i++) {
                    let fullPath = lines[i].trim();
                    if (fullPath === "") continue;
                    let fn = fullPath.split("/").pop();
                    let lowerFn = fn.toLowerCase();
                    let isVid = fn.startsWith("000_") || lowerFn.endsWith(".mp4") || lowerFn.endsWith(".webm") || lowerFn.endsWith(".mkv") || lowerFn.endsWith(".mov") || lowerFn.endsWith(".gif");
                    items.push({
                        fileName: fn,
                        fileUrl: "file://" + fullPath,
                        fullPath: fullPath,
                        isVideo: isVid
                    });
                }
                root.recursiveWallpapers = items;
                root.lastScanTime = Date.now();
            }
        }
    }

    function refreshRecursiveWallpapers(force = false) {
        if (!force && root.recursiveWallpapers.length > 0 && (Date.now() - root.lastScanTime) < 30000) {
            return;
        }
        if (recursiveScanProc.running) {
            if (!force) return;
            recursiveScanProc.running = false;
        }
        recursiveScanProc.running = true;
    }

    function notifyFileDeleted(path) {
        refreshRecursiveWallpapers(true);
    }

    function isFavorite(path) {
        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString();
        return root._favoritesMap[cleanPath.toLowerCase()] === true;
    }

    function toggleFavorite(path) {
        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString();
        let currentFavs = favorites.slice();
        
        let foundIndex = -1;
        for (let i = 0; i < currentFavs.length; i++) {
            if (currentFavs[i].toLowerCase() === cleanPath.toLowerCase()) {
                foundIndex = i;
                break;
            }
        }
        
        if (foundIndex === -1) {
            currentFavs.push(cleanPath);
        } else {
            currentFavs.splice(foundIndex, 1);
        }
        
        root.favorites = currentFavs;
        saveFavorites();
    }

    function selectRandomFavorite() {
        // Filter favorites to include only static images and exclude Wallpaper Engine paths
        const staticFavs = favorites.filter(path => {
            const p = path.toLowerCase();
            const isImage = p.endsWith(".jpg") || p.endsWith(".jpeg") || p.endsWith(".png") || p.endsWith(".webp") || p.endsWith(".avif");
            const isWE = p.includes("431960"); // Steam Workshop ID for Wallpaper Engine
            return isImage && !isWE;
        });

        if (staticFavs.length > 0) {
            const index = Math.floor(Math.random() * staticFavs.length);
            root.select(staticFavs[index]);
            return true;
        }
        return false;
    }

    function selectRandomFromDirectory(dirPath) {
        let cleanPath = dirPath.toString().startsWith("file://") ? dirPath.toString().substring(7) : dirPath.toString();
        // Use a shell command to pick a random image file recursively from the directory and subdirectories
        const cmd = `find -L "${cleanPath}" -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" -o -iname "*.avif" \\) 2>/dev/null | shuf -n 1`;
        
        const proc = Quickshell.exec(["bash", "-c", cmd]);
        proc.finished.connect(() => {
            const result = proc.stdout.readAll().trim();
            if (result !== "") {
                root.select(result);
            }
        });
    }

    function saveFavorites() {
        const data = JSON.stringify(root.favorites);
        const path = Directories.favoritesPathRaw;
        Quickshell.execDetached(["sh", "-c", 'printf "%s" "$1" > "$2"', "sh", data, path]);
    }

    FileView {
        id: favsFile
        path: Directories.favoritesPath
        watchChanges: true
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (Array.isArray(parsed)) {
                    root.favorites = parsed;
                }
            } catch(e) {

            }
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                saveFavorites(); // Create it empty
            }
        }
    }

    // Lockscreen colors file watcher
    FileView {
        id: lockColorsFile
        path: "file://" + Directories.generatedLockColorsPath
        watchChanges: true
        onFileChanged: {
            reload()
        }
        onLoaded: {
            try {
                const content = text();
                if (content.trim() !== "") {
                    MaterialThemeLoader.applyLockColors(content);
                }
            } catch(e) {
                console.error("[Wallpapers] Failed to load lockscreen colors:", e);
            }
        }
        onLoadFailed: error => {
            if (error != FileViewError.FileNotFound) {
                console.error("[Wallpapers] Lockscreen colors load error:", error);
            }
        }
    }

    readonly property string matugenCachedScript: Quickshell.shellPath("scripts/colors/matugen_cached.sh")
    property string _lastLockJsonStr: ""
    property string _pendingMatugenPath: ""
    property string _pendingMatugenHex: ""
    property bool _suppressMatugenWatch: false

    function _runMatugenImage(cleanPath) {
        if (!cleanPath) return;
        if (matugenProc.running || matugenColorProc.running) {
            root._pendingMatugenPath = cleanPath;
            root._pendingMatugenHex = "";
            return;
        }
        matugenProc.filePath = cleanPath;
        matugenProc.running = true;
    }

    function _runMatugenColor(hex) {
        if (!hex) return;
        if (matugenProc.running || matugenColorProc.running) {
            root._pendingMatugenHex = hex;
            root._pendingMatugenPath = "";
            return;
        }
        matugenColorProc.hexColor = hex;
        matugenColorProc.running = true;
    }

    function _drainMatugenQueue() {
        if (matugenProc.running || matugenColorProc.running) return;
        if (root._pendingMatugenPath !== "") {
            const nextPath = root._pendingMatugenPath;
            root._pendingMatugenPath = "";
            Qt.callLater(() => root._runMatugenImage(nextPath));
        } else if (root._pendingMatugenHex !== "") {
            const nextHex = root._pendingMatugenHex;
            root._pendingMatugenHex = "";
            Qt.callLater(() => root._runMatugenColor(nextHex));
        }
    }

    // Helper process to generate material colors (memoized via matugen_cached.sh)
    Process {
        id: matugenProc
        command: [root.matugenCachedScript, "image", scheme, (Config.options.appearance.background.darkmode ? "dark" : "light"), filePath]
        property string filePath
        property string scheme: Config.options.appearance.background.matugenScheme || "scheme-tonal-spot"

        onRunningChanged: if (running) CavaService.stop(); else CavaService.start();
        onExited: (exitCode) => {
            if (exitCode === 0) MaterialThemeLoader.reapplyTheme();
            root._drainMatugenQueue();
        }

        stderr: StdioCollector {
            onStreamFinished: {
                // Look for actual fatal error markers (Matugen v4 specific fatal markers)
                if (this.text.includes("Failed to generate base16 color schemes") || this.text.includes("Invalid PNG signature")) {
                    root.sendNotification("Theming Error", "Failed to process wallpaper. The file might be corrupted.");
                }
            }
        }
    }

    Process {
        id: matugenColorProc
        command: [root.matugenCachedScript, "color", scheme, (Config.options.appearance.background.darkmode ? "dark" : "light"), hexColor]
        property string hexColor
        property string scheme: {
            // When in Basic mode, always use tonal-spot for the system generation
            if (Config.ready && !Config.options.appearance.background.matugen) return "scheme-tonal-spot";
            return Config.options.appearance.background.matugenScheme || "scheme-tonal-spot";
        }

        onRunningChanged: if (running) CavaService.stop(); else CavaService.start();
        onExited: (exitCode) => {
            if (exitCode === 0) {
                const bg = Config.ready ? Config.options.appearance.background : null;
                if (bg && !bg.matugen && bg.matugenThemeFile !== "") {
                    const themesDir = Qt.resolvedUrl("../assets/themes/").toString();
                    const cleanDir = themesDir.startsWith("file://") ? themesDir.substring(7) : themesDir;
                    themeWriteProc.sourcePath = cleanDir + bg.matugenThemeFile;
                    themeWriteProc.running = true;
                } else {
                    MaterialThemeLoader.reapplyTheme();
                }
            }
            root._drainMatugenQueue();
        }

        stderr: StdioCollector {
            onStreamFinished: {
                // Ignore benign errors (missing unrelated files/commands)
                if (this.text.includes("Failed to generate base16 color schemes")) {
                    root.sendNotification("Theming Error", "Failed to generate theme from color.");
                }
            }
        }
    }

    // Process to generate lockscreen matugen colors (cached flat JSON via matugen_cached.sh)
    Process {
        id: matugenLockscreenProc
        command: [
            root.matugenCachedScript,
            "lock-json",
            scheme,
            (Config.options.appearance.background.darkmode ? "dark" : "light"),
            filePath
        ]
        property string filePath
        property string scheme: {
            if (Config.ready && !Config.options.appearance.background.matugen) return "scheme-tonal-spot";
            return Config.options.appearance.background.matugenScheme || "scheme-tonal-spot";
        }

        onRunningChanged: if (running) CavaService.stop(); else CavaService.start();

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const trimmed = this.text.trim();
                    if (trimmed === "") return;
                    const flat = JSON.parse(trimmed);
                    const flatStr = JSON.stringify(flat, null, 2);
                    if (flatStr === root._lastLockJsonStr) return;
                    root._lastLockJsonStr = flatStr;
                    Quickshell.execDetached([
                        "sh", "-c", 'printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
                        "sh", flatStr, Directories.generatedLockColorsPath
                    ]);
                } catch(e) {
                    console.error("[Wallpapers] Failed to process lockscreen matugen:", e);
                }
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (this.text.includes("Failed to generate base16 color schemes") || this.text.includes("Invalid PNG signature")) {
                    Wallpapers.sendNotification("Lockscreen Theming Error", "Failed to process lockscreen wallpaper.");
                }
            }
        }
    }

    function sendNotification(title, body) {
        const iconPath = Directories.home.replace("file://", "") + "/.config/quickshell/nandoroid/assets/icons/NAnDoroid.svg";
        const cmd = [
            "notify-send",
            "-a", "NAnDoroid",
            "-i", iconPath,
            title,
            body
        ];
        Quickshell.execDetached(cmd);
    }

    function getWallpaperPath(source = "desktop") {
        if (source === "lockscreen") {
            return Config.options.lock.wallpaperPath;
        }
        
        if (WallpaperEngineService.active) {
            return WallpaperEngineService.screenshotPath;
        }
        
        return Config.options.appearance.background.wallpaperPath;
    }

    // Debounce matugen execution on rapid wallpaper switching (visual change stays instant)
    Timer {
        id: matugenDebounceTimer
        interval: 600
        repeat: false
        property string pendingPath: ""
        onTriggered: {
            if (pendingPath === "") return;
            const p = pendingPath;
            pendingPath = "";
            root._runMatugenImage(p);
        }
    }

    function scheduleMatugen(cleanPath) {
        if (!cleanPath) return;
        matugenDebounceTimer.pendingPath = cleanPath;
        matugenDebounceTimer.restart();
    }

    function toggleDarkMode() {
        if (!Config.ready) return;
        Config.options.appearance.background.darkmode = !Config.options.appearance.background.darkmode;
        
        // Re-run colors generation
        if (Config.options.appearance.background.matugen) {
            const source = Config.options.appearance.background.matugenSource || "desktop"
            const path = root.getWallpaperPath(source)
            const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString()
            if (cleanPath !== "") {
                matugenDebounceTimer.stop();
                matugenDebounceTimer.pendingPath = "";
                root._runMatugenImage(cleanPath);
            }
        } else if (Config.options.appearance.background.matugenThemeFile !== "") {
            const hex = Config.options.appearance.background.matugenCustomColor
            if (hex) {
                matugenDebounceTimer.stop();
                matugenDebounceTimer.pendingPath = "";
                root._pendingMatugenPath = "";
                root._runMatugenColor(hex);
            }
        } else {
            const hex = Config.options.appearance.background.matugenCustomColor
            if (hex) applyColor(hex)
        }

        // Also regenerate lockscreen colors if using separate wallpaper
        if (Config.options.lock.useSeparateWallpaper && Config.options.lock.wallpaperPath) {
            const lockPath = Config.options.lock.wallpaperPath.toString().replace("file://", "");
            if (lockPath !== "") {
                matugenLockscreenProc.filePath = lockPath
                matugenLockscreenProc.running = true
            }
        }
    }

    function select(path) {
        if (WallpaperEngineService.active || WallpaperEngineService.isRunning) {
            WallpaperEngineService.stop();
        } else {
            WallpaperEngineService.ensureStopped();
        }
        if (MpvpaperService.active) {
            MpvpaperService.stop();
        }
        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString()
        Config.options.appearance.background.wallpaperPath = "file://" + cleanPath
        
        // Sync to lockscreen if separate wallpapers are disabled
        if (Config.options.lock && !Config.options.lock.useSeparateWallpaper) {
            Config.options.lock.wallpaperPath = "file://" + cleanPath
        }

        if (!Config.options.appearance.background.matugen) {
            // Reset from custom accent/theme to matugen-from-wallpaper without triggering an un-debounced run
            root._suppressMatugenWatch = true;
            try {
                Config.options.appearance.background.matugenCustomColor = ""
                Config.options.appearance.background.matugenThemeFile = ""
                Config.options.appearance.background.matugen = true
            } finally {
                root._suppressMatugenWatch = false;
            }
        }
        root.scheduleMatugen(cleanPath);
    }

    function applyScheme(scheme, source = "") {
        if (source === "") source = Config.options.appearance.background.matugenSource || "desktop"
        root._suppressMatugenWatch = true;
        try {
            Config.options.appearance.background.matugenScheme = scheme
            Config.options.appearance.background.matugenSource = source
            Config.options.appearance.background.matugen = true
        } finally {
            root._suppressMatugenWatch = false;
        }
        
        if (Config.options.appearance.background.matugen) {
            const path = root.getWallpaperPath(source)
            const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString()
            if (cleanPath === "") return
            matugenDebounceTimer.stop();
            matugenDebounceTimer.pendingPath = "";
            root._runMatugenImage(cleanPath);
        }

        // Also regenerate lockscreen colors if using separate wallpaper
        if (Config.options.lock.useSeparateWallpaper && Config.options.lock.wallpaperPath) {
            const lockPath = Config.options.lock.wallpaperPath.toString().replace("file://", "");
            if (lockPath !== "") {
                matugenLockscreenProc.filePath = lockPath
                matugenLockscreenProc.running = true
            }
        }
    }

    property bool _applyingTheme: false

    function applyColor(hex, source = "desktop") {
        if (!Config.ready) return;
        var savedApplyingTheme = root._applyingTheme;
        root._applyingTheme = false;

        matugenDebounceTimer.stop();
        matugenDebounceTimer.pendingPath = "";
        root._pendingMatugenPath = "";

        Config.options.appearance.background.matugen = false // Disable wallpaper-based matugen
        Config.options.appearance.background.matugenCustomColor = hex
        Config.options.appearance.background.matugenThemeFile = ""
        Config.options.appearance.background.matugenSource = source
        
        root._runMatugenColor(hex);

        // Accent for desktop only — regenerate lockscreen colors only if using a different wallpaper
        if (source !== "lockscreen" && Config.options.lock.useSeparateWallpaper && Config.options.lock.wallpaperPath) {
            const lockPath = Config.options.lock.wallpaperPath.toString().replace("file://", "");
            const desktopPath = Config.options.appearance.background.wallpaperPath.toString().replace("file://", "");
            if (lockPath !== "" && lockPath !== desktopPath) {
                matugenLockscreenProc.running = false;
                matugenLockscreenProc.filePath = lockPath;
                Qt.callLater(() => { matugenLockscreenProc.running = true; });
            }
        }

        root._applyingTheme = savedApplyingTheme;
    }

    function pickAccent(target = "desktop") {
        // Normalize target name to "lockscreen" if it's "lock"
        const finalTarget = target === "lock" ? "lockscreen" : target;
        const cmd = `
            pkill hyprpicker || true
            sleep 0.5
            HEX=$(hyprpicker --no-fancy)
            if [[ "$HEX" =~ ^#[0-9A-Fa-f]{6}$ ]]; then
                ${Directories.ipcCommandPrefixString} ipc call wallpaper_accent apply_accent "$HEX" "${finalTarget}"
            else
                ${Directories.ipcCommandPrefixString} ipc call wallpaper_accent close_accent
            fi
        `;
        Quickshell.execDetached(["bash", "-c", cmd]);
    }

    IpcHandler {
        target: "wallpaper_accent"
        function apply_accent(hex: string, source: string): void {
            console.log("[Wallpapers] Accent color picked: " + hex + " for " + source);
            root.applyColor(hex, source);
            GlobalStates.accentPickerOpen = false;
        }
        function close_accent(): void {
            GlobalStates.accentPickerOpen = false;
        }
    }

    // Kill hyprpicker if the overlay is closed through other means (shortcut, launcher, etc)
    Connections {
        target: GlobalStates
        function onAccentPickerOpenChanged() {
            if (!GlobalStates.accentPickerOpen) {
                Quickshell.execDetached(["pkill", "hyprpicker"]);
            }
        }
    }

    Process {
        id: themeWriteProc
        command: ["bash", "-c", 'cat "$1" > "$2"', "sh", sourcePath, targetPath]
        property string sourcePath
        property string targetPath: Directories.generatedMaterialThemePath
        onExited: (exitCode) => {
            if (exitCode === 0) {
                MaterialThemeLoader.reapplyTheme();
                if (Config.ready && Config.options.lock.useSeparateWallpaper) {
                    Quickshell.execDetached([
                        "sh", "-c", 'cp "$1" "$2"',
                        "sh", Directories.generatedMaterialThemePath, Directories.generatedLockColorsPath
                    ]);
                }
            }
        }
    }

    Process {
        id: themeReadProc
        command: ["cat", filePath]
        property string filePath
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    MaterialThemeLoader.applyColors(this.text);
                } catch(e) {
                    console.error("[Wallpapers] Theme Load Error:", e);
                }
            }
        }
    }

    function applyTheme(fileName) {
        if (!Config.ready) return;
        matugenDebounceTimer.stop();
        matugenDebounceTimer.pendingPath = "";
        root._pendingMatugenPath = "";
        root._applyingTheme = true;
        const themesDir = Qt.resolvedUrl("../assets/themes/").toString();
        const cleanDir = themesDir.startsWith("file://") ? themesDir.substring(7) : themesDir;
        const fullPath = cleanDir + fileName;
        
        // Update config first for proper dark mode detection in matugen
        const theme = root.findBasicThemeByFile(fileName);
        if (theme) {
            Config.options.appearance.background.matugen = false;
            Config.options.appearance.background.matugenCustomColor = theme.colors[0];
            Config.options.appearance.background.matugenThemeFile = fileName; // Unique identifier
            
            // Automatic mode switching based on theme file
            const lowerFile = fileName.toLowerCase();
            const isLight = lowerFile.includes("latte") || lowerFile.includes("_light") || lowerFile.includes("mercury") || lowerFile.includes("github");
            
            if (isLight && Config.options.appearance.background.darkmode) {
                Config.options.appearance.background.darkmode = false;
            } else if (!isLight && !Config.options.appearance.background.darkmode) {
                Config.options.appearance.background.darkmode = true;
            }

            // Run matugen to generate full system colors (GTK, KDE, etc) from the first basic color
            root._runMatugenColor(theme.colors[0]);
        }

        // 1. apply immediately to UI (for fast feedback)
        themeReadProc.filePath = fullPath;
        themeReadProc.running = true;
        
        // 2. Save for persistence (themeWriteProc.onExited reapplies theme & syncs lockscreen colors)
        themeWriteProc.sourcePath = fullPath;
        themeWriteProc.running = true;

        Qt.callLater(() => {
            root._applyingTheme = false;
        });
    }
    
    function initializeMatugen() {
        if (!Config.ready) {
            configWaitTimer.start();
            return;
        }
        
        if (Config.options.appearance.background.matugen) {
            const source = Config.options.appearance.background.matugenSource || "desktop"
            const path = root.getWallpaperPath(source);
            const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString();
            if (cleanPath !== "") {
                root._runMatugenImage(cleanPath);
            }
        }
    }

    Timer {
        id: configWaitTimer
        interval: 500
        repeat: false
        onTriggered: root.initializeMatugen()
    }

    function findBasicThemeByFile(fileName) {
        return root.basicThemes.find(t => t.file === fileName);
    }

    function selectForLockscreen(path, enableSeparate = true) {
        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString()
        Config.options.lock.wallpaperPath = "file://" + cleanPath
        if (enableSeparate !== false && Config.ready && Config.options.lock) {
            Config.options.lock.useSeparateWallpaper = true;
        }

        if (cleanPath === matugenProc.filePath) {
            // Same wallpaper as desktop — reuse desktop colors, skip duplicate matugen run
            Quickshell.execDetached([
                "sh", "-c", 'cp "$1" "$2"',
                "sh", Directories.generatedMaterialThemePath, Directories.generatedLockColorsPath
            ]);
        } else {
            matugenLockscreenProc.running = false;
            matugenLockscreenProc.filePath = cleanPath
            Qt.callLater(() => { matugenLockscreenProc.running = true; });
        }
    }

    function generateColors(path) {
        const cleanPath = path.toString().startsWith("file://") ? path.toString().substring(7) : path.toString()
        if (Config.options.appearance.background.matugen) {
            root._runMatugenImage(cleanPath);
        }
        // Also generate lockscreen colors if the lockscreen uses this path
        if (Config.options.lock.useSeparateWallpaper &&
            Config.options.lock.wallpaperPath &&
            Config.options.lock.wallpaperPath === path) {
            matugenLockscreenProc.filePath = cleanPath
            matugenLockscreenProc.running = true
        }
    }

    // --- Local reactive state for autoCycle ---
    readonly property bool _autoCycleEnabled: Config.ready && Config.options.appearance.background ? (Config.options.appearance.background.autoCycleEnabled ?? false) : false
    readonly property string _autoCycleDirectory: Config.ready && Config.options.appearance.background ? (Config.options.appearance.background.autoCycleDirectory ?? "") : ""
    readonly property int _autoCycleInterval: Config.ready && Config.options.appearance.background ? (Config.options.appearance.background.autoCycleInterval ?? 30) : 30
    readonly property bool _autoCycleOnlyFavorites: Config.ready && Config.options.appearance.background ? (Config.options.appearance.background.autoCycleOnlyFavorites ?? false) : false

    function setAutoCycle(enabled) {
        if (!Config.ready) return;
        Config.options.appearance.background.autoCycleEnabled = enabled;
        if (enabled) {
            autoCycleTimer.restart();
            root.nextWallpaper();
        }
    }

    function setAutoCycleDirectory(dir) {
        if (!Config.ready) return;
        Config.options.appearance.background.autoCycleDirectory = dir;
        if (_autoCycleEnabled) {
            autoCycleTimer.restart();
            root.nextWallpaper();
        }
    }

    function setAutoCycleInterval(interval) {
        if (!Config.ready) return;
        Config.options.appearance.background.autoCycleInterval = interval;
        if (_autoCycleEnabled) {
            autoCycleTimer.restart();
        }
    }

    function setAutoCycleOnlyFavorites(onlyFavs) {
        if (!Config.ready) return;
        Config.options.appearance.background.autoCycleOnlyFavorites = onlyFavs;
        if (_autoCycleEnabled) {
            autoCycleTimer.restart();
            root.nextWallpaper();
        }
    }

    on_AutoCycleIntervalChanged: {
        if (autoCycleTimer.running) {
            autoCycleTimer.restart();
        }
    }

    on_AutoCycleEnabledChanged: {
        if (_autoCycleEnabled) {
            autoCycleTimer.restart();
            root.nextWallpaper();
        }
    }

    function syncSettings() {
        if (!Config.ready) return;
        const bg = Config.options.appearance.background;
        // Reactive properties _autoCycleEnabled, _autoCycleDirectory, and _autoCycleInterval automatically update via bindings.
        
        
        // Initial theme load on startup/reload
        if (bg.matugen) {
            root.initializeMatugen();
        } else {
            const theme = bg.matugenThemeFile;
            if (theme && theme !== "") {
                root.applyTheme(theme);
            } else if (bg.matugenCustomColor && bg.matugenCustomColor !== "") {
                root.applyColor(bg.matugenCustomColor);
            } else {
                root.applyTheme("mocha.json");
            }
        }

        if (_autoCycleEnabled) {
            // Kickstart the cycle on startup or reload
            autoCycleStartTimer.restart();
        }

        // Generate lockscreen colors on startup if using separate wallpaper
        if (Config.options.lock.useSeparateWallpaper &&
            Config.options.lock.wallpaperPath &&
            Config.options.lock.wallpaperPath !== "" &&
            Config.options.appearance.background.matugen) {
            const lockPath = Config.options.lock.wallpaperPath.toString().replace("file://", "");
            if (lockPath !== "") {
                matugenLockscreenProc.filePath = lockPath;
                matugenLockscreenProc.running = true;
            }
        }
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready) {
                root.syncSettings();
            }
        }
    }

    // --- Sorting ---
    property int sortField: FolderListModel.Name
    property bool sortReversed: false

    // --- Folder Picker ---
    Process {
        id: folderPickerProc
        command: ["zenity", "--file-selection", "--directory", "--title=Select Wallpaper Folder", "--modal"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = this.text.trim();
                if (path !== "") {
                    let current = (Config.options.appearance.background.customFolders || []).slice();
                    if (!current.includes(path)) {
                        current.push(path);
                        Config.options.appearance.background.customFolders = current;
                        root.customFoldersChanged();
                    }
                }
                // Use a timer to ensure the process has fully detached before reopening UI
                reopenTimer.start();
            }
        }
    }

    Timer {
        id: reopenTimer
        interval: 100
        repeat: false
        onTriggered: root.pickerFinished()
    }

    signal customFoldersChanged()
    signal pickerFinished()

    function browseFolder() {
        GlobalStates.wallpaperSelectorOpen = false;
        folderPickerProc.running = true;
    }

    // --- Auto-Cycle Folder Picker ---
    Process {
        id: cycleFolderPickerProc
        command: ["zenity", "--file-selection", "--directory", "--title=Select Wallpapers Directory", "--modal"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = this.text.trim();
                if (path !== "") {
                    root.setAutoCycleDirectory(path);
                }
            }
        }
    }

    function browseCycleFolder() {
        cycleFolderPickerProc.running = true;
    }

    // Model for grid view
    property alias folderModel: model
    FolderListModel {
        id: model
        folder: {
            if (!root._autoCycleEnabled || root._autoCycleDirectory === "") return root.directory;
            let dir = root._autoCycleDirectory;
            if (!dir.startsWith("file://")) dir = "file://" + dir;
            return dir;
        }
        onFolderChanged: {
            if (root._autoCycleEnabled) {
                root.autoCyclePending = true;
                // If the folder changed, we might need to re-trigger the cycle
                autoCycleStartTimer.restart();
            }
        }
        function ciGlob(text) {
            var out = ""
            for (var i = 0; i < text.length; i++) {
                var ch = text[i]
                var lo = ch.toLowerCase()
                var up = ch.toUpperCase()
                if (lo !== up)
                    out += "[" + lo + up + "]"
                else
                    out += ch
            }
            return out
        }
        nameFilters: {
            if (root.searchQuery === "") return root.imagePatterns;
            var ci = ciGlob(root.searchQuery)
            return root.imagePatterns.map(p => `*${ci}*${p.substring(1)}`);
        }
        showDirs: false
        showDotAndDotDot: false
        sortField: root.sortField
        sortReversed: root.sortReversed
        sortCaseSensitive: false
        onCountChanged: {
            if (count > 0 && root._autoCycleEnabled && root.autoCyclePending) {
                root.autoCyclePending = false;
                root.nextWallpaper();
            }
        }
    }

    property bool autoCyclePending: false

    Timer {
        id: autoCycleStartTimer
        interval: 1000 // Give it a bit more time on startup
        repeat: false
        onTriggered: {
            if (!root._autoCycleEnabled) return;
            
            if (model.count > 0) {
                root.nextWallpaper();
            } else {
                root.autoCyclePending = true;
            }
        }
    }

    Component.onCompleted: {
        root.refreshRecursiveWallpapers();
        if (Config.ready) {
            root.syncSettings();
        }
    }

    Connections {
        // Only trigger onMatugenChanged when explicitly changed via UI toggle, not from preset script external changes
        target: (Config.ready && Config.options.appearance) ? Config.options.appearance.background : null
        ignoreUnknownSignals: true
        function onMatugenChanged() {
            if (root._suppressMatugenWatch) return;
            if (!Config.ready) return;
            const bg = Config.options.appearance.background;
            if (bg.matugen) {
                root.initializeMatugen();
            }
        }
    }

    // --- Wallpaper Auto-Cycle ---
    Timer {
        id: autoCycleTimer
        interval: Math.max(1, root._autoCycleInterval) * 60 * 1000
        running: root._autoCycleEnabled && !GameMode.active
        repeat: true
        onTriggered: {
            root.nextWallpaper();
        }
    }

    function nextWallpaper() {
        if (!Config.ready) return;
        if (!root._autoCycleEnabled) return;

        // 1. Rotate only favorites if option is enabled
        if (root._autoCycleOnlyFavorites) {
            const success = root.selectRandomFavorite();
            if (success) return;
        }

        // 2. Directory-based recursive rotation (prefer in-memory scan cache for default dir)
        let targetDir = root._autoCycleDirectory;
        let cleanPath = (targetDir && targetDir !== "") ? (targetDir.toString().startsWith("file://") ? targetDir.toString().substring(7) : targetDir.toString()) : "";
        const defaultDir = Directories.home.replace("file://", "") + "/Pictures/wallpapers";
        const useCache = (cleanPath === "" || cleanPath.replace(/\/+$/, "") === defaultDir.replace(/\/+$/, "")) && root.recursiveWallpapers.length > 0;

        if (useCache) {
            const staticItems = root.recursiveWallpapers.filter(item => !item.isVideo);
            if (staticItems.length > 0) {
                const currentWP = Config.options.appearance.background.wallpaperPath.toString().replace("file://", "").toLowerCase();
                let picked = staticItems[Math.floor(Math.random() * staticItems.length)].fullPath;
                if (staticItems.length > 1 && picked.toLowerCase() === currentWP) {
                    const alt = staticItems.filter(it => it.fullPath.toLowerCase() !== currentWP);
                    if (alt.length > 0) picked = alt[Math.floor(Math.random() * alt.length)].fullPath;
                }
                root.select(picked);
                return;
            }
        }

        const cmd = `
            WP_DIR="${cleanPath}"
            if [ -z "$WP_DIR" ] || [ ! -d "$WP_DIR" ]; then
                if [ -d "$HOME/Pictures/wallpapers" ]; then
                    WP_DIR="$HOME/Pictures/wallpapers"
                elif [ -d "$HOME/Pictures/Wallpapers" ]; then
                    WP_DIR="$HOME/Pictures/Wallpapers"
                fi
            fi
            if [ -n "$WP_DIR" ] && [ -d "$WP_DIR" ]; then
                find -L "$WP_DIR" -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" -o -iname "*.avif" \\) 2>/dev/null | shuf -n 5
            fi
        `;

        const proc = Quickshell.exec(["bash", "-c", cmd]);
        proc.finished.connect(() => {
            const output = proc.stdout.readAll().trim();
            if (output !== "") {
                const lines = output.split("\n").map(l => l.trim()).filter(l => l.length > 0);
                if (lines.length > 0) {
                    const currentWP = Config.options.appearance.background.wallpaperPath.toString().replace("file://", "");
                    let picked = lines[0];
                    if (picked.toLowerCase() === currentWP.toLowerCase() && lines.length > 1) {
                        picked = lines[1];
                    }
                    root.select(picked);
                }
            }
        });
    }
}
