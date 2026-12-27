pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

import "." 

Singleton {
    id: root

    property bool active: false
    property bool previousAutoHide: false
    readonly property string persistencePath: HyprlandCompat.isLua
        ? "~/.config/hypr/nandoroid/user_persistence.lua"
        : "~/.config/hypr/nandoroid/user_persistence.conf"

    property int _prevNotifMode: 0

    function toggle() {
        root.active = !root.active
        const autoDnd = Config.ready ? (Config.options.gameModeState.autoDnd ?? true) : true;
        const keepAwake = Config.ready ? (Config.options.gameModeState.keepAwake ?? true) : true;
        const autoPerformance = Config.ready ? (Config.options.gameModeState.autoPerformance ?? true) : true;
        
        if (root.active) {
            if (Config.ready) {
                root._prevNotifMode = Notifications.mode;
                Config.options.gameModeState.prevSilent = Notifications.silent;
                Config.options.gameModeState.prevCaffeine = Config.options.quickSettings.caffeineActive;
                Config.options.gameModeState.prevPowerProfile = PowerProfileService.currentProfile;
            }
            if (autoDnd) {
                Notifications.mode = 2;
            }
            if (keepAwake && Config.ready) {
                Config.options.quickSettings.caffeineActive = true;
            }
            if (autoPerformance) {
                PowerProfileService.setProfile("performance");
            }
            // --- 1. HANDLE WALLPAPER (OPTIMIZATION) ---
            if (MpvpaperService.active) {
                MpvpaperService.stop();
            }
            const livePath = Config.options.appearance.background.liveWallpaperPath;
            if (WallpaperEngineService.isRunning || (livePath && livePath !== "")) {
                // Store the current live wallpaper path for persistence
                Config.options.gameModeState.previousLiveWallpaperPath = livePath;
                
                // 1. Stop the process
                WallpaperEngineService.stopInternal();
                
                // 2. Clear path in Config so Background.qml displays static wallpaper
                Config.options.appearance.background.liveWallpaperPath = "";
                
                // 3. Check and apply high quality screenshot ONLY IF we were in live mode
                if (livePath && livePath !== "") {
                    screenshotCheckProc.running = true;
                }
            }

            // --- 2. HANDLE HYPRLAND (PERFORMANCE) ---
            // Store current layout to restore it later
            if (typeof HyprlandData !== "undefined" && HyprlandData.activeWorkspace) {
                Config.options.gameModeState.previousLayout = HyprlandData.activeWorkspace.tiledLayout || GlobalStates.hyprlandLayout || "dwindle";
            }

            const rawRules = [
                "animations:enabled 0",
                "decoration:shadow:enabled 0",
                "decoration:blur:enabled 0",
                "general:gaps_in 0",
                "general:gaps_out 0",
                "general:border_size 0",
                "decoration:rounding 0",
                "decoration:inactive_opacity 1",
                "general:allow_tearing 1"
            ];

            const batchCmd = rawRules.map(r => {
                const spaceIdx = r.indexOf(" ");
                const keyPath = r.substring(0, spaceIdx);
                const val = r.substring(spaceIdx + 1);
                const firstColon = keyPath.indexOf(":");
                const section = keyPath.substring(0, firstColon);
                const key = keyPath.substring(firstColon + 1);
                return HyprlandCompat.keywordStr(section, key, val);
            });
            
            // Apply via hyprctl immediately
            Quickshell.execDetached(HyprlandCompat.batch(batchCmd))
            
            // Persist to file
            const realPath = root.persistencePath.replace(/^~/, Directories.home.replace("file://", ""));
            if (HyprlandCompat.isLua) {
                const luaBlock = `-- GAMEMODE_START\n` +
                                 `hl.config({\n` +
                                 `    animations = { enabled = false },\n` +
                                 `    decoration = {\n` +
                                 `        shadow = { enabled = false },\n` +
                                 `        blur = { enabled = false },\n` +
                                 `        rounding = 0,\n` +
                                 `        inactive_opacity = 1\n` +
                                 `    },\n` +
                                 `    general = {\n` +
                                 `        gaps_in = 0,\n` +
                                 `        gaps_out = 0,\n` +
                                 `        border_size = 0,\n` +
                                 `        allow_tearing = true\n` +
                                 `    }\n` +
                                 `})\n` +
                                 `-- GAMEMODE_END`;
                const pyCmd = `import sys\n` +
                              `path = sys.argv[1]\n` +
                              `new_block = sys.argv[2]\n` +
                              `try:\n` +
                              `    content = open(path).read()\n` +
                              `except Exception:\n` +
                              `    content = ""\n` +
                              `import re\n` +
                              `content = re.sub(r"-- GAMEMODE_START.*?-- GAMEMODE_END\\\\s*", "", content, flags=re.DOTALL)\n` +
                              `content = content.strip()\n` +
                              `if content:\n` +
                              `    content += chr(10) + chr(10)\n` +
                              `content += new_block + chr(10)\n` +
                              `open(path, "w").write(content)`
                Quickshell.execDetached(["python3", "-c", pyCmd, realPath, luaBlock]);
            } else {
                const persistCmd = `sed -i '/animations:enabled/d; /decoration:shadow:enabled/d; /decoration:blur:enabled/d; /general:gaps_in/d; /general:gaps_out/d; /general:border_size/d; /decoration:rounding/d; /decoration:inactive_opacity/d; /general:allow_tearing/d' ${realPath} 2>/dev/null || true; ` +
                    rawRules.map(c => `echo "${c.replace(' ', ' = ')}" >> ${realPath}`).join('; ');
                Quickshell.execDetached(["bash", "-c", persistCmd]);
            }

        } else {
            const autoDnd = Config.ready ? (Config.options.gameModeState.autoDnd ?? true) : true;
            const keepAwake = Config.ready ? (Config.options.gameModeState.keepAwake ?? true) : true;
            const autoPerformance = Config.ready ? (Config.options.gameModeState.autoPerformance ?? true) : true;
            if (autoDnd) {
                Notifications.mode = root._prevNotifMode;
            }
            if (keepAwake && Config.ready) {
                Config.options.quickSettings.caffeineActive = Config.options.gameModeState.prevCaffeine;
            }
            if (autoPerformance && Config.options.gameModeState.prevPowerProfile) {
                PowerProfileService.setProfile(Config.options.gameModeState.prevPowerProfile);
            }
            // --- 1. REVERT WALLPAPER ---
            if (Config.options.gameModeState.previousLiveWallpaperPath !== "") {
                // Restore live wallpaper path to Config
                Config.options.appearance.background.liveWallpaperPath = Config.options.gameModeState.previousLiveWallpaperPath;
                
                // Restart live wallpaper
                WallpaperEngineService.applyInternal(Config.options.gameModeState.previousLiveWallpaperPath);
            }

            // --- 2. REVERT HYPRLAND ---
            // Cleanup from persistence file BEFORE reload
            const realPath = root.persistencePath.replace(/^~/, Directories.home.replace("file://", ""));
            const cleanupCmd = HyprlandCompat.isLua
                ? `sed -i '/-- GAMEMODE_START/,/-- GAMEMODE_END/d' ${realPath} 2>/dev/null || true`
                : `sed -i '/animations:enabled/d; /decoration:shadow:enabled/d; /decoration:blur:enabled/d; /general:gaps_in/d; /general:gaps_out/d; /general:border_size/d; /decoration:rounding/d; /decoration:inactive_opacity/d; /general:allow_tearing/d' ${realPath} 2>/dev/null || true`;
            
            Quickshell.execDetached(["bash", "-c", `${cleanupCmd} && hyprctl reload`]);

            // Re-enforce other persistence (like layout) because reload wiped them
            const timer = Qt.createQmlObject('import QtQuick; Timer { interval: 800; repeat: false; }', root);
            timer.triggered.connect(() => {
                if (typeof HyprlandData !== 'undefined') {
                    // Restore layout explicitly if we saved it
                    if (Config.options.gameModeState.previousLayout !== "") {
                        Quickshell.execDetached(HyprlandCompat.keyword("general", "layout", `"${Config.options.gameModeState.previousLayout}"`));
                    }

                    if (!HyprlandCompat.isLua) {
                        const reapplyCmd = `cat ${realPath} 2>/dev/null | sed 's/ = / /g' | xargs -I {} hyprctl keyword {} || true`;
                        Quickshell.execDetached(["bash", "-c", reapplyCmd]);
                    }
                    HyprlandData.fetchInitialLayout();
                }
                
                // Clear state after restoration
                Config.options.gameModeState.previousLiveWallpaperPath = "";
                Config.options.gameModeState.previousLayout = "";
                
                timer.destroy();
            });
            timer.start();
        }
    }

    // Helper component to check screenshot file existence
    Process {
        id: screenshotCheckProc
        command: ["test", "-s", WallpaperEngineService.screenshotPath]
        onExited: (code) => {
            const livePath = Config.options.gameModeState.previousLiveWallpaperPath;
            if (code === 0 && livePath && livePath !== "") {
                // File exists and we were using a live wallpaper, use it!
                Wallpapers.select(WallpaperEngineService.screenshotPath);
            }
        }
    }

    // Specialized check for startup to handle missing /tmp files after restart
    Process {
        id: startupWallpaperCheck
        command: ["test", "-s", WallpaperEngineService.screenshotPath]
        onExited: (code) => {
            const livePath = Config.options.gameModeState.previousLiveWallpaperPath;
            if (code === 0 && livePath && livePath !== "") {
                // Screenshot exists and we should be in WE mode (via persistence)
                Wallpapers.select(WallpaperEngineService.screenshotPath);
            } else {
                // Either no screenshot or we weren't in WE mode.
                // If livePath is empty, it means we chose a static wallpaper before.
                if (livePath && livePath !== "") {
                    recoveryTimer.start();
                }
            }
        }
    }

    Timer {
        id: recoveryTimer
        interval: 1000 // Delay to ensure Wallpaper service has loaded favorites
        repeat: false
        onTriggered: {
            if (!Wallpapers.selectRandomFavorite()) {
                const fallback = Config.options.appearance.background.autoCycleDirectory || (Directories.home + "/Pictures/Wallpapers");
                Wallpapers.selectRandomFromDirectory(fallback);
            }
        }
    }

    function fetchActiveState() {
        fetchActiveStateProc.running = true
    }

    Process {
        id: fetchActiveStateProc
        running: true
        command: ["bash", "-c", "hyprctl getoption animations:enabled -j | jq -e '.int == 0 or .bool == false' >/dev/null"]
        onExited: (code) => {
            root.active = (code === 0)
            if (root.active && Config.ready) {
                startupWallpaperCheck.running = true;
            }
        }
    }

    function updateStatusBar() {
        if (!Config.ready) return;
        if (root.active) {
            root.previousAutoHide = Config.options.statusBar.autoHide;
            Config.options.statusBar.autoHide = true;
        } else {
            Config.options.statusBar.autoHide = root.previousAutoHide;
        }
    }

    onActiveChanged: {
        updateStatusBar();
    }

    // Ensure we check startup state when config is ready if it wasn't before
    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready) {
                if (root.active) {
                    root.previousAutoHide = Config.options.statusBar.autoHide;
                    Config.options.statusBar.autoHide = true;
                    startupWallpaperCheck.running = true;
                }
            }
        }
    }
}
