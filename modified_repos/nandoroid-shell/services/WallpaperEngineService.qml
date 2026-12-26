pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

Singleton {
    id: root

    signal liveFadeRequested()
    property bool loading: false
    property string errorMessage: ""
    property bool isRunning: activeProcess.running
    property bool isPaused: false
    property bool isInstalled: false
    property bool isApplying: false 
    
    readonly property bool active: (Config.ready && Config.options.appearance.background.liveWallpaperPath !== "") || isRunning
    
    property var activeProperties: ({}) 
    property var savedConfigs: ({})
    property string selectedWallpaperId: ""
    property string searchQuery: ""
    property bool sortReversed: false
    // Settings (Bound to Config)
    property int targetFps: Config.ready ? Config.options.wallpaperEngine.fps : 30
    property int volume: Config.ready ? Config.options.wallpaperEngine.volume : 15
    property bool silent: Config.ready ? Config.options.wallpaperEngine.silent : false
    property bool autoPause: Config.ready ? Config.options.wallpaperEngine.autoPause : true
    property bool disableParticles: Config.ready ? Config.options.wallpaperEngine.disableParticles : true
    property bool disableParallax: Config.ready ? Config.options.wallpaperEngine.disableParallax : false
    property bool disableMouse: Config.ready ? Config.options.wallpaperEngine.disableMouse : false
    property bool disableAudioProcessing: Config.ready ? Config.options.wallpaperEngine.disableAudioProcessing : false
    property string scaling: Config.ready ? Config.options.wallpaperEngine.scaling : "fill"
    property bool noPbo: Config.ready ? Config.options.wallpaperEngine.noPbo : true


    readonly property string cacheDir: Directories.home.replace("file://", "") + "/.cache/nandoroid"
    readonly property string cacheFile: cacheDir + "/we_configs.json"
    readonly property string workshopPath: Directories.home.replace("file://", "") + "/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/workshop/content/431960"
    readonly property string screenshotPath: "/tmp/nandoroid_live_wp.png"
    property int screenshotVersion: 0

    readonly property ListModel currentProperties: ListModel { id: propsModel }
    readonly property ListModel allResults: ListModel { id: allResultsModel }
    readonly property ListModel results: ListModel { id: resultsModel }

    onSearchQueryChanged: updateFilteredResults()
    onSortReversedChanged: updateFilteredResults()

    function updateFilteredResults() {
        resultsModel.clear();
        const query = searchQuery.toLowerCase().trim();
        const tempResults = [];
        
        for (let i = 0; i < allResultsModel.count; i++) {
            const item = allResultsModel.get(i);
            if (query === "" || 
            item.title.toLowerCase().includes(query) || 
            item.id.toLowerCase().includes(query)) {

            // Deep copy item data to append
            const copy = {};
            for (let key in item) {
                if (key !== "index") copy[key] = item[key];
            }
            tempResults.push(copy);
            }
        }

        // Sort results by title (case-insensitive)
        tempResults.sort((a, b) => {
            const cmp = a.title.localeCompare(b.title, undefined, {sensitivity: 'base'});
            return sortReversed ? -cmp : cmp;
        });

        for (let item of tempResults) {
            resultsModel.append(item);
        }
    }
    Timer {
        id: lowerTimer
        interval: 1000
        repeat: true
        property int count: 0
        onTriggered: {
            Quickshell.execDetached(["hyprctl", "dispatch", HyprlandCompat.dspLower("class:.*wallpaperengine.*")]);
            count++;
            if (count > 5) {
                count = 0;
                stop();
            }
        }
    }

    // --- Persistence Logic ---

    Process {
        id: cacheLoader
        command: ["sh", "-c", `mkdir -p "${cacheDir}" && touch "${cacheFile}" && cat "${cacheFile}"`]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text.trim() !== "") {
                    try { 
                        root.savedConfigs = JSON.parse(this.text);
                        console.log("[WallpaperEngine] Cache loaded");
                    } catch(e) { 
                        console.error("[WallpaperEngine] Cache parse error:", e);
                        root.savedConfigs = {}; 
                    }
                }
                root.checkInitialApply();
            }
        }
    }

    property var _propsCache: ({})
    readonly property string weThumbsDir: Directories.genericCache + "/nandoroid/we_thumbs"
    property string _currentWeId: ""

    Timer {
        id: saveCacheTimer
        interval: 400
        repeat: false
        onTriggered: {
            const data = JSON.stringify(root.savedConfigs);
            Quickshell.execDetached([
                "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
                "sh", data, cacheFile
            ]);
        }
    }

    function loadCache() { cacheLoader.running = true; }

    function saveCache() {
        if (!selectedWallpaperId) return;
        let configs = Object.assign({}, root.savedConfigs);
        configs[selectedWallpaperId] = root.activeProperties;
        root.savedConfigs = configs;
        saveCacheTimer.restart();
    }

    function checkInitialApply() {
        if (Config.ready) {
            const lastPath = Config.options.appearance.background.liveWallpaperPath;
            if (lastPath && lastPath !== "") {
                let parts = lastPath.split('/');
                let id = parts[parts.length - 1];
                root.fetchProperties(lastPath, id);
                root.applyInternal(lastPath);
            }
        }
    }

    // --- Property Management ---

    function _extractPropsFromMetadata(metadata) {
        const props = [];
        const generalProps = (metadata && metadata.general && metadata.general.properties) ? metadata.general.properties : null;
        if (!generalProps) return props;
        const sortedKeys = Object.keys(generalProps).sort((a, b) => {
            const oa = (generalProps[a].order !== undefined && generalProps[a].order !== null) ? generalProps[a].order : 999;
            const ob = (generalProps[b].order !== undefined && generalProps[b].order !== null) ? generalProps[b].order : 999;
            return oa - ob;
        });
        const ignoredTypes = { group: true, directory: true, color: true, text: true, font: true, file: true };
        for (let i = 0; i < sortedKeys.length; i++) {
            const key = sortedKeys[i];
            if (key.toLowerCase() === "schemecolor" || key.startsWith("ui_browse")) continue;
            const val = generalProps[key];
            const pType = String(val.type || "unknown");
            if (ignoredTypes[pType]) continue;
            props.push({
                key: key,
                text: String(val.text !== undefined ? val.text : key),
                type: pType,
                default_value: val.value,
                min: (val.min !== undefined && val.min !== null) ? Number(val.min) : 0.0,
                max: (val.max !== undefined && val.max !== null) ? Number(val.max) : 1.0,
                step: (val.step !== undefined && val.step !== null) ? Number(val.step) : 0.1,
                options_json: JSON.stringify(val.options || [])
            });
        }
        return props;
    }

    function _populateProperties(data) {
        for (let i = 0; i < data.length; i++) {
            const prop = data[i];
            if (root.activeProperties[prop.key] === undefined) {
                root.activeProperties[prop.key] = prop.default_value;
            }
            const currentVal = root.activeProperties[prop.key];
            root.currentProperties.append({
                "propKey": prop.key, "propText": prop.text, "propType": prop.type,
                "valBool": (String(currentVal) === "true" || String(currentVal) === "1"),
                "valNum": parseFloat(currentVal || 0.0),
                "valStr": String(currentVal !== undefined ? currentVal : ""),
                "propMin": prop.min, "propMax": prop.max, "propStep": prop.step,
                "options_json": prop.options_json
            });
        }
        root.activeProperties = Object.assign({}, root.activeProperties);
    }

    function fetchProperties(folderPath, wallpaperId) {
        if (!folderPath) return;
        root.selectedWallpaperId = wallpaperId || "";
        propsModel.clear();
        let saved = root.savedConfigs[root.selectedWallpaperId] || {};
        root.activeProperties = Object.assign({}, saved);

        // 1. Check in-memory parsed properties cache
        if (root.selectedWallpaperId && root._propsCache[root.selectedWallpaperId]) {
            root._populateProperties(root._propsCache[root.selectedWallpaperId]);
            return;
        }

        // 2. Reuse metadata already parsed by scanProcess (avoids spawning python3)
        if (root.selectedWallpaperId && root.allResults.count > 0) {
            for (let i = 0; i < root.allResults.count; i++) {
                const it = root.allResults.get(i);
                if (it && it.id === root.selectedWallpaperId && it.metadata) {
                    const parsed = root._extractPropsFromMetadata(it.metadata);
                    root._propsCache[root.selectedWallpaperId] = parsed;
                    root._populateProperties(parsed);
                    return;
                }
            }
        }

        // 3. Fallback (e.g. cold startup before workshop scan completes)
        let cleanPath = folderPath.toString();
        if (cleanPath.startsWith("file://")) cleanPath = cleanPath.substring(7);
        propsProcess.command = ["python3", "-c", propsProcess.script, cleanPath];
        propsProcess.running = true;
    }

    function resetProperties(folderPath) {
        if (!selectedWallpaperId) return;
        let configs = Object.assign({}, root.savedConfigs);
        delete configs[selectedWallpaperId];
        root.savedConfigs = configs;
        saveCacheTimer.restart();
        fetchProperties(folderPath, selectedWallpaperId);
    }

    Process {
        id: propsProcess
        readonly property string script: `
import os, json, sys
folder_path = sys.argv[1]
project_json = os.path.join(folder_path, "project.json")
props = []
if os.path.exists(project_json):
    try:
        with open(project_json, "r", encoding="utf-8", errors="ignore") as f:
            content = f.read()
            if content.startswith("\\ufeff"): content = content[1:]
            data = json.loads(content)
            general_props = data.get("general", {}).get("properties", {})
            sorted_keys = sorted(general_props.keys(), key=lambda k: general_props[k].get("order", 999))
            for key in sorted_keys:
                if key.lower() == "schemecolor" or key.startswith("ui_browse"): continue
                val = general_props[key]
                p_type = val.get("type", "unknown")
                if p_type in ["group", "directory", "color", "text", "font", "file"]: continue
                props.append({
                    "key": key, "text": str(val.get("text", key)), "type": str(p_type),
                    "default_value": val.get("value"),
                    "min": float(val.get("min")) if val.get("min") is not None else 0.0,
                    "max": float(val.get("max")) if val.get("max") is not None else 1.0,
                    "step": float(val.get("step")) if val.get("step") is not None else 0.1,
                    "options_json": json.dumps(val.get("options", []))
                })
    except: pass
print(json.dumps(props))
        `
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text);
                    if (root.selectedWallpaperId) {
                        root._propsCache[root.selectedWallpaperId] = data;
                    }
                    root._populateProperties(data);
                } catch (e) { console.error("[WallpaperEngine] Props parse error:", e); }
            }
        }
    }

    function updateProperty(key, value) {
        if (root.activeProperties[key] === value) return;
        root.resume();
        let newProps = Object.assign({}, root.activeProperties);
        newProps[key] = value;
        root.activeProperties = newProps;
        for (let i = 0; i < root.currentProperties.count; i++) {
            if (root.currentProperties.get(i).propKey === key) {
                if (typeof value === "boolean") root.currentProperties.setProperty(i, "valBool", value);
                else if (typeof value === "number") root.currentProperties.setProperty(i, "valNum", value);
                else root.currentProperties.setProperty(i, "valStr", String(value));
                break;
            }
        }
        saveCache();
    }

    // --- Core Lifecycle ---

    function apply(folderPath, previewPath = "") {
        if (!folderPath) return;
        let cleanPath = folderPath.toString();
        if (cleanPath.startsWith("file://")) cleanPath = cleanPath.substring(7);
        
        root.liveFadeRequested();
        root.isApplying = true; // Block auto-pause until screenshot ready
        stopInternal();
        
        if (Config.ready) {
            Config.options.appearance.background.liveWallpaperPath = cleanPath;
            if (previewPath !== "") Config.options.appearance.background.wallpaperPath = previewPath;
        }
        applyInternal(cleanPath);
    }

    function applyInternal(path) {
        root.resume();
        applyTimer.targetFolder = path;
        applyTimer.start();
    }

    Timer {
        id: applyTimer
        property string targetFolder
        interval: 500; repeat: false
        onTriggered: {
            let monitorName = "eDP-1";
            if (HyprlandData.monitors.length > 0) {
                let primary = HyprlandData.monitors.find(m => m.focused) || HyprlandData.monitors[0];
                monitorName = primary.name;
            }
            let fpsStr = String(root.targetFps);
            let volStr = String(root.volume);
            let isSilent = root.silent;
            let sPath = root.screenshotPath;
            let props = root.activeProperties;
            let weId = targetFolder.replace(/\/+$/, "").split("/").pop();
            root._currentWeId = weId;
            let cachedThumb = root.weThumbsDir + "/" + weId + ".png";

            // Reuse cached live screenshot immediately for Matugen if available
            Quickshell.execDetached([
                "sh", "-c",
                'mkdir -p "$1"; if [ -s "$2" ]; then cp -f "$2" "$3"; else rm -f "$3"; fi',
                "sh", root.weThumbsDir, cachedThumb, sPath
            ]);
            
            // Batch Hyprland commands to reduce IPC overhead
            const batchCmd = [
                HyprlandCompat.rawKeywordStr("layerrule", "'layer:background,linux-wallpaperengine'"),
                HyprlandCompat.rawKeywordStr("layerrule", "'layer:background,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'workspace -1,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'noanim,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'noinitialfocus,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'pin,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'float,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'size 100% 100%,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'move 0 0,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'nofocus,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'noshadow,class:.*wallpaperengine.*'"),
                HyprlandCompat.rawKeywordStr("windowrule", "'noblur,class:.*wallpaperengine.*'")
            ].join(" ; ");
            
            Quickshell.execDetached(["hyprctl", "--batch", batchCmd]);
            
            // Failsafe: force it to the bottom after it spawns
            lowerTimer.start();
            
            let args = ["linux-wallpaperengine", "--screen-root", monitorName, "--use-gl", "--clamp", "border", "--no-fullscreen-pause"];
            
            args.push("--scaling", root.scaling);
            if (root.noPbo) args.push("--no-pbo");
            if (root.disableParticles) args.push("--disable-particles");
            if (root.disableParallax) args.push("--disable-parallax");
            if (root.disableMouse) args.push("--disable-mouse");
            if (root.disableAudioProcessing) args.push("--no-audio-processing");
            
            args.push("--fps", fpsStr, "--volume", volStr);
            if (isSilent) args.push("--silent");
            args.push("--screenshot", sPath, "--screenshot-delay", "500");
            for (let key in props) {
                let val = props[key];
                let valStr = String(val);
                if (typeof val === "boolean") valStr = val ? "1" : "0";
                args.push("--set-property", key + "=" + valStr);
            }
            args.push(targetFolder);
            activeProcess.command = args;
            activeProcess.running = true;
            matugenWatchTimer.attempts = 0;
            matugenWatchTimer.restart();
            
            // Failsafe: stop forced running after 8 seconds even if screenshot fails
            applyFinishFailsafe.restart();
        }
    }

    Timer {
        id: applyFinishFailsafe
        interval: 65000
        repeat: false
        onTriggered: {
            if (root.isApplying) {
                console.log("[WallpaperEngine] Apply failsafe triggered (65s)");
                root.isApplying = false;
                CavaService.restart();
                root.updatePauseState();
            }
        }
    }

    function fetch(force = false) {
        if (loading) return;
        if (!force && allResults.count > 0 && errorMessage === "") return;
        loading = true; errorMessage = ""; allResults.clear();
        scanProcess.running = true;
    }

    Process {
        id: scanProcess
        command: ["python3", "-c", `
import os, json
base_path = os.path.expanduser("${root.workshopPath}")
wallpapers = []
if os.path.exists(base_path):
    for folder in sorted(os.listdir(base_path)):
        folder_path = os.path.join(base_path, folder)
        if os.path.isdir(folder_path):
            project_json = os.path.join(folder_path, "project.json")
            if os.path.exists(project_json):
                try:
                    with open(project_json, "r", encoding="utf-8", errors="ignore") as f:
                        content = f.read()
                        if content.startswith("\\ufeff"): content = content[1:]
                        data = json.loads(content)
                        wallpapers.append({
                            "id": folder, "title": data.get("title", folder),
                            "preview": "file://" + os.path.join(folder_path, data.get("preview", "")),
                            "folder": folder_path, "metadata": data
                        })
                except: pass
print(json.dumps(wallpapers))
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                try {
                    const data = JSON.parse(this.text);
                    if (data.length === 0) root.errorMessage = "No wallpapers found";
                    else { 
                        for (let item of data) root.allResults.append(item); 
                        root.updateFilteredResults();
                    }
                } catch (e) { root.errorMessage = "Error parsing wallpaper data"; }
            }
        }
    }

    property bool _isIntentionalStop: false

    onIsRunningChanged: {
        if (isRunning) {
            lowerTimer.count = 0;
            lowerTimer.start();
        }
    }

    Process {
        id: activeProcess
        onExited: (exitCode) => { 
            root.isPaused = false; 
            
            // If we intentionally stopped this process, ignore its exit code
            if (root._isIntentionalStop) {
                root._isIntentionalStop = false;
                return;
            }

            // Detect if process crashed or exited prematurely while we were trying to apply it
            if (root.isApplying) {
                if (exitCode !== 0) {
                    console.warn("[WallpaperEngine] Process failed to start with code:", exitCode);
                    root.handleApplyError("Process exited with error code " + exitCode);
                } else if (!activeProcess.running) {
                    root.handleApplyError("Process exited unexpectedly");
                }
            }
        }
        stderr: StdioCollector {
            id: activeStderr
        }
    }

    function handleApplyError(reason) {
        if (!root.isApplying) return;
        
        console.error("[WallpaperEngine] Apply Error:", reason);
        root.isApplying = false;
        matugenWatchTimer.stop();
        applyFinishFailsafe.stop();
        
        // Notify user
        Wallpapers.sendNotification("Live Wallpaper Error", "Failed to apply live wallpaper. Falling back to a random static wallpaper.");
        
        // Clean up
        root.stopInternal();
        
        // Reset config to static mode
        if (Config.ready) {
            Config.options.appearance.background.liveWallpaperPath = "";
            const success = Wallpapers.selectRandomFavorite();
            if (!success) Wallpapers.initializeMatugen();
        }
    }

    Process {
        id: checkFileProc
        command: ["test", "-s", root.screenshotPath]
        onExited: (code) => {
            if (code === 0) {
                console.log("[WallpaperEngine] Screenshot detected, processing Matugen...");
                matugenWatchTimer.stop();
                // Persist screenshot in per-wallpaper cache for faster re-apply
                if (root._currentWeId !== "") {
                    const cachedThumb = root.weThumbsDir + "/" + root._currentWeId + ".png";
                    Quickshell.execDetached([
                        "sh", "-c", 'mkdir -p "$1" && cp -f "$2" "$3"',
                        "sh", root.weThumbsDir, root.screenshotPath, cachedThumb
                    ]);
                }
                root.screenshotVersion = root.screenshotVersion + 1;
                Wallpapers.generateColors(root.screenshotPath);

                if (root.isApplying) {
                    root.isApplying = false;
                    CavaService.restart();
                    root.updatePauseState();
                }
            }
        }
    }

    Timer {
        id: matugenWatchTimer
        interval: 1000; repeat: true; property int attempts: 0
        onTriggered: {
            attempts++;
            
            // Log-based error detection
            const currentLogs = activeStderr.text.toLowerCase();
            if (currentLogs.includes("failed to load") || 
                currentLogs.includes("error loading wallpaper") || 
                currentLogs.includes("could not open project.json")) {
                matugenWatchTimer.stop();
                root.handleApplyError("Wallpaper Engine reported a fatal error during loading.");
                return;
            }

            if (attempts > 60) { 
                matugenWatchTimer.stop(); 
                if (root.isApplying) { 
                    root.handleApplyError("Timeout waiting for wallpaper to render (60s)");
                }
                return; 
            }
            checkFileProc.running = true;
        }
    }

    function stop() {
        root.liveFadeRequested();
        stopInternal();
        if (Config.ready) {
            Config.options.appearance.background.liveWallpaperPath = "";
            Config.options.gameModeState.previousLiveWallpaperPath = "";
        }
    }

    function stopInternal() {
        root.isApplying = false;
        matugenWatchTimer.stop();
        applyFinishFailsafe.stop();

        if (activeProcess.running) {
            root._isIntentionalStop = true;
            activeProcess.running = false;
        }
        
        Quickshell.execDetached(["sh", "-c", "pkill -CONT -f linux-wallpaperengine; pkill -KILL -f linux-wallpaperengine"]);
        root.isPaused = false;
    }

    function pause() {
        if (root.isRunning && !root.isPaused && !root.isApplying) {
            console.log("[WallpaperEngine] Pausing (SIGSTOP)");
            Quickshell.execDetached(["pkill", "-STOP", "-f", "linux-wallpaperengine"]);
            root.isPaused = true;
        }
    }

    function resume() {
        if (root.isRunning && root.isPaused) {
            console.log("[WallpaperEngine] Resuming (SIGCONT)");
            Quickshell.execDetached(["pkill", "-CONT", "-f", "linux-wallpaperengine"]);
            root.isPaused = false;
        }
    }

    function updatePauseState() {
        if (root.isApplying || !root.autoPause || !root.isRunning || !HyprlandData.activeWorkspace) return;
        const currentWsId = HyprlandData.activeWorkspace.id;
        const shellClasses = ["Quickshell", "nandoroid-settings", "nandoroid-monitor", "wayland-dashboard", "waybar", "ags", "fuzzel", "linux-wallpaperengine"];
        const realWindows = HyprlandData.windowList.filter(win => {
            return win.workspace.id === currentWsId && !shellClasses.includes(win.class) && win.mapped && win.class !== ""; 
        });
        if (realWindows.length > 0) root.pause();
        else root.resume();
    }

    Timer { id: pauseDebounceTimer; interval: 500; repeat: false; onTriggered: updatePauseState() }

    Connections {
        target: HyprlandData; enabled: root.autoPause && root.isRunning
        function onWindowListChanged() { pauseDebounceTimer.restart(); }
        function onActiveWindowChanged() { pauseDebounceTimer.restart(); }
    }

    Connections {
        target: Config; function onReadyChanged() { if (Config.ready) root.loadCache(); }
    }

    Connections {
        target: Session; ignoreUnknownSignals: true
        function onLockedChanged() {
            if (Session.locked) {
                if (Config.ready && Config.options.lock && Config.options.lock.useSeparateWallpaper) root.pause();
            } else pauseDebounceTimer.restart();
        }
    }

    Process {
        id: checkInstallation; command: ["which", "linux-wallpaperengine"]; running: true
        onExited: (code) => { root.isInstalled = (code === 0); }
    }

    Component.onCompleted: { if (Config.ready) root.loadCache(); }

    Component.onDestruction: {
        root.stopInternal();
    }
}
