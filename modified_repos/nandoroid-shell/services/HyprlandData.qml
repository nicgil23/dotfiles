pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../core"

/**
 * Provides Hyprland workspace and window data via hyprctl JSON.
 * Listens to raw Hyprland events and refreshes data on changes.
 */
Singleton {
    id: root
    signal layoutChanged()
    property var windowList: []
    property var windowByAddress: ({})
    property var workspaces: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var activeWindow: null
    property var monitorSpecialWorkspace: ({}) // monitorName → special name or ""

    function isSpecialActiveOn(monitorName) {
        return root.monitorSpecialWorkspace[monitorName] !== undefined && root.monitorSpecialWorkspace[monitorName] !== "";
    }
    
    function hyprlandClientsForWorkspace(workspaceId) {
        return root.windowList.filter(win => win.workspace.id === workspaceId);
    }

    readonly property bool fullscreenActive: {
        if (!activeWorkspace) return false;
        return windowList.some(win => {
            if (win.workspace.id !== activeWorkspace.id) return false;
            return (win.fullscreen ?? 0) >= 2 || (win.fullscreenClient ?? 0) >= 2;
        });
    }

    function updateWindowList() { getClients.running = true; }
    function updateMonitors() { getMonitors.running = true; }
    function updateWorkspaces() {
        getWorkspaces.running = true;
        getActiveWorkspace.running = true;
    }
    function updateAll() {
        updateWindowList();
        updateMonitors();
        updateWorkspaces();
        updateActiveWindow();
    }

    function updateActiveWindow() { getActiveWindow.running = true; }
    
    function updateMonitorsDelayed(delayMs) {
        const d = delayMs !== undefined ? delayMs : 800;
        monitorUpdateTimer.interval = d;
        monitorUpdateTimer.restart();
    }
    
    // Targeted Update Timers
    Timer { id: windowUpdateTimer; interval: 350; repeat: false; onTriggered: updateWindowList() }
    Timer { id: workspaceUpdateTimer; interval: 200; repeat: false; onTriggered: updateWorkspaces() }
    Timer { id: monitorUpdateTimer; interval: 1000; repeat: false; onTriggered: updateMonitors() }
    Timer { id: activeWinUpdateTimer; interval: 150; repeat: false; onTriggered: updateActiveWindow() }

    // Leading + trailing debounce: react instantly on the first event,
    // coalesce follow-up bursts into one trailing refresh
    function refreshWindowsSmart() {
        if (windowUpdateTimer.running) {
            windowUpdateTimer.restart();
        } else {
            updateWindowList();
        }
    }

    Process {
        id: layoutProc
    }

    readonly property string persistencePath: HyprlandCompat.isLua
        ? "~/.config/hypr/nandoroid/user_persistence.lua"
        : "~/.config/hypr/nandoroid/user_persistence.conf"

    function setLayout(targetLayout) {
        if (!targetLayout) return;

        // Apply immediately without extra quotes
        layoutProc.exec(HyprlandCompat.keyword("general", "layout", targetLayout));

        if (HyprlandCompat.isLua) {
            const luaBlock = `-- LAYOUT_START\n` +
                             `hl.config({\n` +
                             `    general = {\n` +
                             `        layout = "${targetLayout}"\n` +
                             `    }\n` +
                             `})\n` +
                             `-- LAYOUT_END`
            const pyCmd = `import sys, re; path = sys.argv[1]; new_block = sys.argv[2]\n` +
                          `try:\n` +
                          `    content = open(path).read()\n` +
                          `except Exception:\n` +
                          `    content = ""\n` +
                          `pattern = r"-- LAYOUT_START.*?-- LAYOUT_END\\s*"\n` +
                          `content = re.sub(pattern, "", content, flags=re.DOTALL)\n` +
                          `content = content.strip()\n` +
                          `if content:\n` +
                          `    content += chr(10) + chr(10)\n` +
                          `content += new_block + chr(10)\n` +
                          `open(path, "w").write(content)`
            const realPath = root.persistencePath.replace(/^~/, Directories.home.replace("file://", ""));
            Quickshell.execDetached(["python3", "-c", pyCmd, realPath, luaBlock]);
        } else {
            const cmd = `sed -i '/general:layout/d' ${root.persistencePath} 2>/dev/null || true; echo "general:layout = ${targetLayout}" >> ${root.persistencePath}`;
            Quickshell.execDetached(["bash", "-c", cmd]);
        }

        GlobalStates.hyprlandLayout = targetLayout;
        root.layoutChanged();
        workspaceUpdateTimer.restart(); // Refresh data with a small delay
    }

    function setWorkspaceTransition(style) {
        if (!style) return;
        const validStyle = (style === "slidevert" || style === "vertical") ? "slidevert" : "slide";
        Quickshell.execDetached(HyprlandCompat.keyword("animation", "workspaces", `"1,5,wind,${validStyle}"`));

        if (HyprlandCompat.isLua) {
            const luaBlock = `-- WS_ANIM_START\n` +
                             `hl.config({\n` +
                             `    animations = {\n` +
                             `        animation = "workspaces, 1, 5, wind, ${validStyle}"\n` +
                             `    }\n` +
                             `})\n` +
                             `-- WS_ANIM_END`
            const pyCmd = `import sys, re; path = sys.argv[1]; new_block = sys.argv[2]\n` +
                          `try:\n` +
                          `    content = open(path).read()\n` +
                          `except Exception:\n` +
                          `    content = ""\n` +
                          `pattern = r"-- WS_ANIM_START.*?-- WS_ANIM_END\\s*"\n` +
                          `content = re.sub(pattern, "", content, flags=re.DOTALL)\n` +
                          `content = content.strip()\n` +
                          `if content:\n` +
                          `    content += chr(10) + chr(10)\n` +
                          `content += new_block + chr(10)\n` +
                          `open(path, "w").write(content)`
            const realPath = root.persistencePath.replace(/^~/, Directories.home.replace("file://", ""));
            Quickshell.execDetached(["python3", "-c", pyCmd, realPath, luaBlock]);
        } else {
            const cmd = `sed -i '/animation = workspaces/d' ${root.persistencePath} 2>/dev/null || true; echo "animation = workspaces, 1, 5, wind, ${validStyle}" >> ${root.persistencePath}`;
            Quickshell.execDetached(["bash", "-c", cmd]);
        }
    }

    function cycleLayout(forward = true) {
        const layouts = ["dwindle", "master", "scrolling"];
        const current = root.activeWorkspace?.tiledLayout || GlobalStates.hyprlandLayout || "dwindle";
        let index = layouts.indexOf(current);
        if (index === -1) index = 0;
        
        if (forward) {
            index = (index + 1) % layouts.length;
        } else {
            index = (index - 1 + layouts.length) % layouts.length;
        }
        
        setLayout(layouts[index]);
    }

    function fetchInitialLayout() {
        fetchLayoutProc.running = true;
    }

    Process {
        id: fetchLayoutProc
        command: ["hyprctl", "getoption", "general:layout", "-j"]
        onExited: (code) => {
            if (code === 0) {
                try {
                    const data = JSON.parse(stdout.readAll());
                    if (data && data.str) {
                        const cleanStr = data.str.replace(/"/g, "").trim();
                        if (cleanStr && GlobalStates.availableLayouts.includes(cleanStr)) {
                            GlobalStates.hyprlandLayout = cleanStr;
                        }
                    }
                } catch(e) {}
            }
        }
    }
    
    Component.onCompleted: {
        updateAll();
        fetchInitialLayout();
    }

    // Also populate special workspace from monitor data
    function reloadSpecialWorkspaceState() {
        var temp = {};
        var mons = root.monitors;
        for (var i = 0; i < mons.length; i++) {
            var sw = mons[i].specialWorkspace;
            temp[mons[i].name] = sw && sw.name ? sw.name.replace("special:", "").trim() : "";
        }
        root.monitorSpecialWorkspace = temp;
    }
    
    Component.onDestruction: {
        getClients.terminate();
        getMonitors.terminate();
        getWorkspaces.terminate();
        getActiveWorkspace.terminate();
        getActiveWindow.window = null;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const name = event.name;
            
            // Ignore high-frequency / irrelevant events
            if (["openlayer", "closelayer", "screencast", "mousemove", "power"].includes(name)) return;
            
            if (name === "workspace" || name === "focusedmon") {
                workspaceUpdateTimer.restart();
                activeWinUpdateTimer.restart();
            } else if (name === "activewindow" || name === "activewindowv2") {
                activeWinUpdateTimer.restart();
            } else if (name === "windowtitlev2") {
                const raw = String(event.data || "");
                const sep = raw.indexOf(",");
                if (sep !== -1) {
                    const addr = "0x" + raw.substring(0, sep).trim().replace(/^0x/, "");
                    const newTitle = raw.substring(sep + 1);
                    const win = root.windowByAddress[addr];
                    if (win) {
                        win.title = newTitle;
                        root.windowListChanged();
                        return;
                    }
                }
                windowUpdateTimer.restart();
            } else if (name === "windowtitle") {
                // Handled in-place by windowtitlev2 without spawning hyprctl clients -j
                return;
            } else if (["openwindow", "closewindow", "movewindow", "fullscreen", "changefloatingmode"].includes(name)) {
                refreshWindowsSmart();
            } else if (name === "monitoradded" || name === "monitorremoved") {
                monitorUpdateTimer.restart();
            } else if (name === "activelayout") {
                // Just refresh data without heavy window listing if possible
                workspaceUpdateTimer.restart();
            } else if (name === "activespecial" || name === "activespecialv2") {
                var parts = event.data.split(',');
                var monName = name === "activespecial" ? parts[1] : parts[2];
                var specialName = name === "activespecial" ? parts[0] : parts[1];
                var temp = Object.assign({}, root.monitorSpecialWorkspace);
                temp[monName] = specialName.replace("special:", "").trim();
                root.monitorSpecialWorkspace = temp;
                refreshWindowsSmart();
            } else {
                // Fallback for other events
                refreshTimer.restart();
                refreshWindowsSmart();
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 400
        repeat: false
        onTriggered: {
            updateWorkspaces();
            updateActiveWindow();
        }
    }

    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsCollector
            onStreamFinished: {
                const results = clientsCollector.text.toString().trim();
                Qt.callLater(() => {
                    try {
                        if (results && results !== "null") {
                            root.windowList = JSON.parse(results);
                            let temp = {};
                            for (let i = 0; i < root.windowList.length; ++i) {
                                let win = root.windowList[i];
                                temp[win.address] = win;
                            }
                            root.windowByAddress = temp;
                        }
                    } catch (e) {
                        console.error("HyprlandData: JSON Parse error for clients: " + e);
                    }
                });
            }
        }
        stderr: StdioCollector {
            id: clientsStderr
            onStreamFinished: {
                const err = clientsStderr.text.trim();
                if (err) console.warn("HyprlandData Stderr: " + err);
            }
        }
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsCollector
            onStreamFinished: {
                const results = monitorsCollector.text.trim();
                Qt.callLater(() => {
                    try {
                        if (results) {
                            root.monitors = JSON.parse(results);
                            root.reloadSpecialWorkspaceState();
                        }
                    } catch(e) { console.error("HyprlandData: JSON Parse error for monitors", e) }
                });
            }
        }
    }

    Process {
        id: getWorkspaces
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            id: workspacesCollector
            onStreamFinished: {
                const results = workspacesCollector.text.trim();
                Qt.callLater(() => {
                    try {
                        if (results) {
                            var raw = JSON.parse(results);
                            root.workspaces = raw.filter(ws => ws.id >= 1 && ws.id <= 100);
                            let temp = {};
                            for (var i = 0; i < root.workspaces.length; ++i) {
                                var ws = root.workspaces[i];
                                temp[ws.id] = ws;
                            }
                            root.workspaceById = temp;
                        }
                    } catch(e) { console.error("HyprlandData: JSON Parse error for workspaces", e) }
                });
            }
        }
    }

    Process {
        id: getActiveWorkspace
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            id: activeWorkspaceCollector
            onStreamFinished: {
                const results = activeWorkspaceCollector.text.trim();
                Qt.callLater(() => {
                    try {
                        if (results) root.activeWorkspace = JSON.parse(results);
                    } catch(e) { console.error("HyprlandData: JSON Parse error for active workspace", e) }
                });
            }
        }
    }

    Process {
        id: getActiveWindow
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            id: activeWindowCollector
            onStreamFinished: {
                var raw = activeWindowCollector.text.trim();
                Qt.callLater(() => {
                    try {
                        if (raw === "{}" || raw === "" || raw === "null") {
                            root.activeWindow = null;
                        } else {
                            root.activeWindow = JSON.parse(raw);
                        }
                    } catch(e) { console.error("HyprlandData: JSON Parse error for active window", e) }
                });
            }
        }
    }
}
