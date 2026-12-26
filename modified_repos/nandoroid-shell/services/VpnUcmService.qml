pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

/**
 * Handles VPN UCM (GlobalProtect) state and toggle.
 */
Singleton {
    id: root

    property bool active: false
    readonly property string scriptPath: Directories.home.replace("file://", "") + "/.config/hypr/scripts/vpn-ucm.sh"

    function _checkNow() {
        activeStateProc.running = false;
        activeStateProc.running = true;
    }

    function toggle() {
        Quickshell.execDetached(["bash", root.scriptPath]);
        postToggleTimer.restart();
    }

    Timer {
        id: postToggleTimer
        interval: 2000
        repeat: false
        onTriggered: root._checkNow()
    }

    // Active state check process
    Process {
        id: activeStateProc
        command: ["pgrep", "-x", "openconnect"]
        onExited: (exitCode) => {
            root.active = (exitCode === 0);
        }
    }

    // Only poll when Quick Settings is open or VPN is active (not every 3s idle)
    Timer {
        id: pollTimer
        interval: 5000
        running: GlobalStates.quickSettingsOpen || root.active
        repeat: true
        triggeredOnStart: true
        onTriggered: root._checkNow()
    }

    Connections {
        target: Network
        function onNetworkNameChanged() {
            root._checkNow();
        }
    }

    Component.onCompleted: root._checkNow()
}
