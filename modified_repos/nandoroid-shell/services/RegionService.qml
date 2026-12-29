pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

import "../core"
import "../core/functions" as Functions

Singleton {
    id: root

    property string _pendingFullPath: ""

    Timer {
        id: fullDelayTimer
        interval: 300
        repeat: false
        onTriggered: {
            const autoSave = (Config.ready && Config.options.screenshot) ? Config.options.screenshot.autoSave : true;
            const autoCopy = (Config.ready && Config.options.screenshot) ? Config.options.screenshot.autoCopy : true;
            const rawSaveDir = (Config.ready && Config.options.screenshot) ? Config.options.screenshot.savePath : "~/Pictures/Screenshots";
            const finalSaveDir = Functions.FileUtils.trimFileProtocol(rawSaveDir);
            const tempDir = Functions.FileUtils.trimFileProtocol(Directories.screenshotTemp);
            const tempPath = `${tempDir}/full-${Date.now()}.png`;
            const copyCmd = autoCopy ? ` | tee >(wl-copy)` : "";
            const focusedName = Hyprland.focusedMonitor?.name ?? "";
            const matchedScreen = focusedName ? Quickshell.screens.find(s => s.name === focusedName) : null;
            if (matchedScreen) GlobalStates.activeScreen = matchedScreen;
            const grimCmd = focusedName !== "" ? `grim -o '${Functions.StringUtils.shellSingleQuoteEscape(focusedName)}' -` : `grim -`;
            const bashCmd = autoSave
                ? `mkdir -p "${tempDir}" && mkdir -p "${finalSaveDir}" && ${grimCmd} | tee "${tempPath}" ${copyCmd} > "${finalSaveDir}/Screenshot_$(date +%Y-%m-%d-%H-%M-%S).png"`
                : `mkdir -p "${tempDir}" && ${grimCmd} | tee "${tempPath}" ${copyCmd} > /dev/null`;

            root._pendingFullPath = tempPath;
            fullScreenshotProc.command = ["bash", "-c", bashCmd];
            fullScreenshotProc.running = true;
        }
    }

    Process {
        id: fullScreenshotProc
        onExited: (exitCode) => {
            if (exitCode === 0 && root._pendingFullPath !== "") {
                GlobalStates.screenshotTaken(root._pendingFullPath);
                root._pendingFullPath = "";
            }
        }
    }

    function fullScreenshot() { fullDelayTimer.restart(); }
    function screenshot() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "screenshot"])) }
    function search() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "search"])) }
    function ocr() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "ocr"])) }
    function mathOcr() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "mathOcr"])) }
    function record() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "record"])) }
    function recordWithSound() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "recordWithSound"])) }
    function recordFullscreenWithSound() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "recordFullscreenWithSound"])) }
    function qrcode() { Quickshell.execDetached(Directories.ipcPrefix.concat(["ipc", "call", "region", "qrcode"])) }
}
