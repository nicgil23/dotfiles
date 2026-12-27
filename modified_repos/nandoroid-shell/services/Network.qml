pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "./network"

/**
 * Network service using nmcli.
 */
Singleton {
    id: root

    property bool wifi: true
    property bool ethernet: false
    property var wiredConnections: []

    property bool wifiEnabled: false
    onWifiEnabledChanged: {
        if (wifiEnabled) {
            update();
            wifiDeviceProc.exec(wifiDeviceProc.command);
        }
    }
    
    // WARP VPN properties
    property bool warpConnected: false
    property bool warpCLIInstalled: false

    function toggleWarp() {
        if (!warpCLIInstalled) return;
        // Let the warpMonitor streaming process set the real state.
        if (warpConnected) {
            warpDisconnectProc.running = true;
        } else {
            warpConnectProc.running = true;
        }
    }

    property bool wifiScanning: false
    property bool wifiConnecting: connectProc.running
    property WifiAccessPoint wifiConnectTarget
    property var wifiNetworks: []
    readonly property var friendlyWifiNetworks: {
        const p = root.savedPriorities;
        return wifiNetworks.slice().sort((a, b) => {
            if (a.active && !b.active) return -1;
            if (!a.active && b.active) return 1;
            if (a.priority !== b.priority) return b.priority - a.priority;
            return b.strength - a.strength;
        });
    }
    property string wifiStatus: "disconnected"
    property bool captivePortal: false
    property string lastError: ""
    property string lastErrorSsid: ""
    property string _pendingConnectSsid: ""
    property string _stderrBuffer: ""

    property var pendingAddNetwork: null

    signal connectionFailed(string ssid, string reason)
    signal openAddNetworkRequested(string ssid, string securityType)

    function requestAddNetworkDialog(ssid = "", securityType = "psk") {
        pendingAddNetwork = { ssid: ssid, securityType: securityType };
        openAddNetworkRequested(ssid, securityType);
    }

    function clearError() {
        lastError = "";
        lastErrorSsid = "";
    }

    function openCaptivePortal() {
        captivePortalProc.exec(["sh", "-c", "$HOME/.config/hypr/scripts/captive-portal-detector.sh open"]);
    }

    property string networkName: ""
    property int networkStrength: 0
    property var savedConnections: []
    property string materialSymbol: root.ethernet
        ? "lan"
        : root.wifiEnabled
            ? (root.wifiStatus === "connected" || root.wifiStatus === "limited" || root.wifiStatus === "portal")
                ? (root.networkStrength > 66 ? "wifi" :
                   root.networkStrength > 33 ? "wifi_2_bar" :
                   root.networkStrength > 0 ? "wifi_1_bar" :
                   "")
                : (root.wifiStatus === "connecting")
                    ? "wifi_password"
                    : "wifi_off"
            : "wifi_off"

    property string materialSymbolBackground: root.ethernet
        ? ""
        : root.wifiEnabled && (root.wifiStatus === "connected" || root.wifiStatus === "connecting" || root.wifiStatus === "limited" || root.wifiStatus === "portal")
            ? "wifi"
            : ""

    // Control
    function enableWifi(enabled = true) {
        enableWifiProc.exec(["nmcli", "radio", "wifi", enabled ? "on" : "off"]);
    }

    function toggleWifi() {
        enableWifi(!wifiEnabled);
    }

    function rescanWifi() {
        wifiScanning = true;
        rescanProcess.exec(rescanProcess.command);
    }

    function cancelRescanWifi() {
        rescanProcess.running = false;
        wifiScanning = false;
    }

    function connectToWifiNetwork(accessPoint) {
        clearError();
        accessPoint.askingPassword = false;
        root.wifiConnectTarget = accessPoint;
        root._pendingConnectSsid = accessPoint.ssid;
        root._stderrBuffer = "";
        if (accessPoint.isSaved) {
            connectProc.exec(["nmcli", "connection", "up", "id", accessPoint.ssid]);
        } else {
            connectProc.exec(["nmcli", "dev", "wifi", "connect", accessPoint.ssid]);
        }
    }

    function disconnectWifiNetwork() {
        if (activeNetwork) disconnectProc.exec(["nmcli", "connection", "down", activeNetwork.ssid]);
    }

    function forgetNetwork(ssidOrName) {
        forgetProc.exec(["sh", "-c", `
            target="$1"
            nmcli connection delete id "$target"
            current_ssid=$(nmcli -t -f ACTIVE,SSID d w | grep '^yes:' | cut -d: -f2)
            if [ "$current_ssid" = "$target" ]; then
                dev=$(nmcli -t -f DEVICE,TYPE d | grep 'wifi' | cut -d: -f1 | head -n1)
                if [ -n "$dev" ]; then
                    nmcli device disconnect "$dev"
                fi
            fi
        `, "sh", ssidOrName]);
    }

    function setAutoConnect(ssid, enabled) {
        autoConnectProc.exec(["nmcli", "connection", "modify", "id", ssid, "connection.autoconnect", enabled ? "yes" : "no"]);
    }

    function setPriority(ssid, priority) {
        // Update locally first for immediate UI response
        let p = Object.assign({}, savedPriorities);
        p[ssid] = priority;
        savedPriorities = p;
        autoConnectProc.exec(["nmcli", "connection", "modify", "id", ssid, "connection.autoconnect-priority", priority.toString()]);
    }

    function connectWithPassword(ssid, password, hidden = false, autoconnect = true, securityType = "psk") {
        clearError();
        root._pendingConnectSsid = ssid;
        root._stderrBuffer = "";
        const ac = autoconnect ? "yes" : "no";
        const isOpenNet = (securityType === "open" || securityType === "owe") || (!password && securityType !== "psk" && securityType !== "wep");

        if (isOpenNet) {
            if (hidden) {
                const addArgs = [
                    "connection", "add", "type", "wifi", "ifname", "*",
                    "con-name", ssid, "ssid", ssid,
                    "wifi.hidden", "yes",
                    "connection.autoconnect", ac
                ];
                if (securityType === "owe") {
                    addArgs.push("wifi-sec.key-mgmt", "owe");
                }
                connectProc.exec([
                    "sh", "-c",
                    'ssid="$1"; shift; nmcli connection delete id "$ssid" >/dev/null 2>&1 || true; nmcli "$@" && nmcli connection up id "$ssid"',
                    "sh", ssid
                ].concat(addArgs));
            } else {
                connectProc.exec([
                    "sh", "-c",
                    'ssid="$1"; ac="$2"; nmcli dev wifi connect "$ssid" && nmcli connection modify id "$ssid" connection.autoconnect "$ac"',
                    "sh", ssid, ac
                ]);
            }
            return;
        }

        const cmdArgs = ["dev", "wifi", "connect", ssid, "password", password];
        if (securityType === "wep") {
            cmdArgs.push("wep-key-type", "key");
        }
        if (hidden) {
            cmdArgs.push("hidden", "yes");
        }
        const secFlag = (securityType === "wep")
            ? "802-11-wireless-security.wep-key-flags"
            : "802-11-wireless-security.psk-flags";

        connectProc.exec([
            "sh", "-c",
            'ssid="$1"; ac="$2"; flag="$3"; shift 3; nmcli "$@" && nmcli connection modify id "$ssid" connection.autoconnect "$ac" "$flag" 0',
            "sh", ssid, ac, secFlag
        ].concat(cmdArgs));
    }

    function connectEnterprise(config) {
        if (!config || !config.ssid) return;
        clearError();
        const ssid = config.ssid;
        root._pendingConnectSsid = ssid;
        root._stderrBuffer = "";

        const eap = (config.eap || "peap").toLowerCase();
        const ac = (config.autoconnect !== false) ? "yes" : "no";

        const args = [
            "connection", "add", "type", "wifi", "ifname", "*",
            "con-name", ssid, "ssid", ssid,
            "connection.autoconnect", ac,
            "wifi-sec.key-mgmt", "wpa-eap",
            "802-1x.eap", eap,
            "802-1x.password-flags", "0"
        ];

        if (config.hidden) {
            args.push("wifi.hidden", "yes");
        }
        if (config.identity) {
            args.push("802-1x.identity", config.identity);
        }
        if (config.anonymousIdentity) {
            args.push("802-1x.anonymous-identity", config.anonymousIdentity);
        }
        if (eap === "peap" || eap === "ttls") {
            const p2 = (config.phase2Auth || (eap === "ttls" ? "pap" : "mschapv2")).toLowerCase();
            args.push("802-1x.phase2-auth", p2);
        }
        if (config.password && eap !== "tls") {
            args.push("802-1x.password", config.password);
        }
        if (eap === "tls") {
            if (config.clientCertPath) args.push("802-1x.client-cert", config.clientCertPath);
            if (config.privateKeyPath) args.push("802-1x.private-key", config.privateKeyPath);
            if (config.password) {
                args.push("802-1x.private-key-password", config.password);
                args.push("802-1x.private-key-password-flags", "0");
            }
        }
        if (config.caCertPath) {
            args.push("802-1x.ca-cert", config.caCertPath);
            args.push("802-1x.system-ca-certs", "no");
        } else if (config.useSystemCaCerts) {
            args.push("802-1x.system-ca-certs", "yes");
        } else {
            args.push("802-1x.system-ca-certs", "no");
        }
        if (config.domainSuffixMatch) {
            args.push("802-1x.domain-suffix-match", config.domainSuffixMatch);
        }

        connectProc.exec([
            "sh", "-c",
            'ssid="$1"; shift; nmcli connection delete id "$ssid" >/dev/null 2>&1 || true; nmcli "$@" && nmcli connection up id "$ssid"',
            "sh", ssid
        ].concat(args));
    }

    function getSavedPassword(ssid) {
        // Use pkexec to force polkit authentication for viewing sensitive data (PSK or 802.1X)
        passwordRecoveryProc.exec([
            "sh", "-c",
            'pkexec nmcli -s -g 802-11-wireless-security.psk,802-1x.password connection show "$1" | awk "NF {print; exit}"',
            "sh", ssid
        ]);
    }

    function toggleWiredConnection(uuid, active) {
        if (active) {
            wiredDownProc.exec(["nmcli", "connection", "down", uuid]);
        } else {
            wiredUpProc.exec(["nmcli", "connection", "up", uuid]);
        }
    }

    Process { id: wiredUpProc; onExited: root.update() }
    Process { id: wiredDownProc; onExited: root.update() }

    property var wiredDetails: ({})
    function fetchWiredDetails(uuid) {
        wiredDetailsProc.exec(["nmcli", "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,GENERAL.HWADDR", "connection", "show", uuid]);
    }

    Process {
        id: wiredDetailsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const details = {};
                lines.forEach(line => {
                    const parts = line.split(":");
                    if (parts.length >= 2) {
                        details[parts[0].toLowerCase()] = parts[1];
                    }
                });
                root.wiredDetails = details;
            }
        }
    }

    signal passwordRecovered(string password)

    readonly property WifiAccessPoint activeNetwork: wifiNetworks.find(n => n.active) ?? null

    Process { id: enableWifiProc }

    Process { id: captivePortalProc }

    Process {
        id: connectProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: SplitParser {
            onRead: line => root.update()
        }
        stderr: SplitParser {
            onRead: line => {
                const trimmed = line.trim();
                if (trimmed.length > 0) {
                    root._stderrBuffer += (root._stderrBuffer ? " " : "") + trimmed;
                }
                if (trimmed.includes("Secrets were required") && root.wifiConnectTarget) {
                    root.wifiConnectTarget.askingPassword = true;
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            const targetSsid = root.wifiConnectTarget ? root.wifiConnectTarget.ssid : root._pendingConnectSsid;
            if (exitCode !== 0) {
                let reason = "Connection failed";
                const err = root._stderrBuffer;
                if (err.includes("Secrets were required") || err.includes("No secrets")) {
                    reason = "Authentication failed or wrong credentials";
                } else if (err.includes("No network with SSID")) {
                    reason = "Network not found";
                } else if (err.toLowerCase().includes("timeout")) {
                    reason = "Connection timed out";
                } else if (err.length > 0) {
                    reason = err.replace(/^Error:\s*/i, "");
                }
                root.lastError = reason;
                root.lastErrorSsid = targetSsid;
                root.connectionFailed(targetSsid, reason);
            } else {
                root.clearError();
            }

            if (root.wifiConnectTarget) {
                root.wifiConnectTarget.askingPassword = (exitCode !== 0 && exitCode !== 10);
            }
            root.wifiConnectTarget = null;
            root._pendingConnectSsid = "";
            root.update();
        }
    }

    Process {
        id: disconnectProc
        stdout: SplitParser {
            onRead: line => root.update()
        }
    }

    Process {
        id: forgetProc
        onExited: (exitCode, exitStatus) => root.update()
    }

    // One-shot check for initial state & availability
    Process {
        id: warpInitProc
        command: ["bash", "-c", "command -v warp-cli >/dev/null 2>&1 && warp-cli status || echo 'MISSING'"]
        stdout: SplitParser {
            onRead: data => {
                const text = data.trim();
                if (text === "MISSING") {
                    root.warpCLIInstalled = false;
                    root.warpConnected = false;
                } else {
                    root.warpCLIInstalled = true;
                    if (data.includes("Connected")) root.warpConnected = true;
                    else if (data.includes("Disconnected")) root.warpConnected = false;
                }
            }
        }
        onExited: {
            // Start streaming monitor once we know warp-cli is available
            if (root.warpCLIInstalled) {
                warpMonitor.running = true;
            }
        }
    }

    // Streaming monitor: blocks and outputs on status changes
    Process {
        id: warpMonitor
        command: ["warp-cli", "--listen", "status"]
        stdout: SplitParser {
            onRead: data => {
                if (data.includes("Connected")) root.warpConnected = true;
                else if (data.includes("Disconnected")) root.warpConnected = false;
            }
        }
        onExited: (exitCode) => {
            if (root.warpCLIInstalled && exitCode === 0) {
                // Normal exit (e.g. warp-svc stopped) — wait before retry
                restartWarpMonitor.start();
            }
        }
    }

    Timer {
        id: restartWarpMonitor
        interval: 5000
        repeat: false
        onTriggered: {
            if (root.warpCLIInstalled) warpMonitor.running = true;
        }
    }

    Process {
        id: warpConnectProc
        command: ["warp-cli", "connect"]
    }

    Process {
        id: warpDisconnectProc
        command: ["warp-cli", "disconnect"]
    }

    Process {
        id: autoConnectProc
    }

    Process {
        id: advancedSettingsProc
        command: ["nm-connection-editor"]
    }

    Process {
        id: passwordRecoveryProc
        stdout: StdioCollector {
            onStreamFinished: root.passwordRecovered(text.trim())
        }
    }

    Process {
        id: rescanProcess
        command: ["nmcli", "dev", "wifi", "list", "--rescan", "yes"]
        onExited: {
            wifiScanning = false;
            getNetworks.running = true;
        }
    }

    Timer {
        id: debounceUpdateTimer
        interval: 300
        repeat: false
        onTriggered: {
            wifiStatusProcess.exec(wifiStatusProcess.command);
            updateSavedConnections.exec(updateSavedConnections.command);
            if (!root.wifiEnabled) return;
            updateConnectionType.startCheck();
            updateNetworkName.exec(updateNetworkName.command);
            getNetworks.exec(getNetworks.command);
        }
    }

    // Status update
    function update() {
        debounceUpdateTimer.restart();
    }

    Process {
        id: subscriber
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: root.update()
        }
    }

    property bool advEditorAvailable: false
    Process {
        id: advEditorCheckProc
        command: ["sh", "-c", "command -v nm-connection-editor >/dev/null 2>&1 && echo yes || echo no"]
        stdout: StdioCollector {
            onStreamFinished: root.advEditorAvailable = text.trim() === "yes"
        }
    }

    function openAdvancedSettings() {
        if (advEditorAvailable) {
            Quickshell.execDetached(["nm-connection-editor"]);
        } else {
            Quickshell.execDetached(["kitty", "-e", "nmtui"]);
        }
    }

    function updateConnectionPassword(ssid, password, reconnect) {
        pendingReconnectSsid = reconnect ? ssid : "";
        modifyPskProc.exec(["nmcli", "connection", "modify", "id", ssid, "802-11-wireless-security.psk", password]);
    }

    property string pendingReconnectSsid: ""
    Process {
        id: modifyPskProc
        onExited: {
            if (root.pendingReconnectSsid !== "") {
                savedUpProc.exec(["nmcli", "connection", "up", "id", root.pendingReconnectSsid]);
                root.pendingReconnectSsid = "";
            }
            root.update();
        }
    }

    function connectSavedNetwork(ssid) {
        savedUpProc.exec(["nmcli", "connection", "up", "id", ssid]);
    }

    Process { id: savedUpProc; onExited: root.update() }

    property string wifiDevice: ""
    property var wifiDetails: ({})

    function fetchWifiDetails() {
        if (root.wifiDevice === "") {
            wifiDeviceProc.exec(wifiDeviceProc.command);
            return;
        }
        wifiDetailsProc.exec(["nmcli", "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,GENERAL.HWADDR", "device", "show", root.wifiDevice]);
    }

    Process {
        id: wifiDeviceProc
        command: ["sh", "-c", `nmcli -t -f DEVICE,TYPE,STATE d | awk -F: '{if ($2=="wifi") {if (first=="") first=$1; if ($3=="connected") {print $1; found=1; exit}}} END {if (!found && first!="") print first}'`]
        stdout: StdioCollector {
            onStreamFinished: {
                const dev = text.trim().split("\n")[0] || "";
                root.wifiDevice = dev;
                if (dev !== "") {
                    wifiDetailsProc.exec(["nmcli", "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,GENERAL.HWADDR", "device", "show", dev]);
                } else {
                    root.wifiDetails = {};
                }
            }
        }
    }

    Process {
        id: wifiDetailsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const details = {};
                lines.forEach(line => {
                    const idx = line.indexOf(":");
                    if (idx !== -1) {
                        details[line.substring(0, idx).toLowerCase()] = line.substring(idx + 1);
                    }
                });
                root.wifiDetails = details;
            }
        }
    }

    Process {
        id: updateSavedConnections
        command: ["nmcli", "-t", "-f", "NAME,TYPE,AUTOCONNECT,AUTOCONNECT-PRIORITY,UUID,DEVICE", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                const names = [];
                const wired = [];
                const priorities = {};
                const autoconn = {};
                lines.forEach(line => {
                    const parts = line.split(":");
                    if (parts.length >= 2) {
                        const name = parts[0];
                        const type = parts[1];
                        const ac = parts[2];
                        const priority = parts[3] ? parseInt(parts[3]) : 0;
                        const uuid = parts[4];
                        const device = parts[5];

                        if (type === "802-11-wireless") {
                            names.push(name);
                            priorities[name] = priority;
                            autoconn[name] = (ac !== "no");
                        } else if (type === "802-3-ethernet") {
                            autoconn[name] = (ac !== "no");
                            wired.push({
                                name: name,
                                type: type,
                                priority: priority,
                                uuid: uuid,
                                device: device,
                                active: device !== "" && device !== "--"
                            });
                        }
                    }
                });
                root.savedConnections = names;
                root.savedPriorities = priorities;
                root.savedAutoConnect = autoconn;
                root.wiredConnections = wired;
            }
        }
    }

    property var savedPriorities: ({})
    property var savedAutoConnect: ({})

    Component.onCompleted: {
        update()
        wifiDeviceProc.exec(wifiDeviceProc.command);
        advEditorCheckProc.exec(advEditorCheckProc.command);
        // Initial check; warpMonitor starts automatically after detection.
        warpInitProc.running = true
    }

    Process {
        id: updateConnectionType
        property string buffer: ""
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE d status && nmcli -t -f CONNECTIVITY g"]
        running: false
        function startCheck() {
            buffer = "";
            running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                updateConnectionType.buffer += data + "\n";
            }
        }
        onExited: (exitCode, exitStatus) => {
            const lines = buffer.trim().split('\n');
            const connectivity = lines.pop();
            let hasEthernet = false;
            let hasWifi = false;
            let isPortal = false;
            let status = "disconnected";
            lines.forEach(line => {
                if (line.includes("ethernet") && line.includes("connected"))
                    hasEthernet = true;
                else if (line.includes("wifi:")) {
                    if (line.includes("disconnected")) status = "disconnected";
                    else if (line.includes("connected")) {
                        hasWifi = true;
                        status = "connected";
                        if (connectivity === "portal") {
                            isPortal = true;
                            status = "portal";
                        } else if (connectivity === "limited") {
                            hasWifi = false;
                            status = "limited";
                        }
                    }
                    else if (line.includes("connecting")) status = "connecting";
                    else if (line.includes("unavailable")) status = "disabled";
                }
            });
            root.wifiStatus = status;
            root.captivePortal = isPortal;
            root.ethernet = hasEthernet;
            root.wifi = hasWifi;
        }
    }

    Process {
        id: wifiStatusProcess
        command: ["nmcli", "radio", "wifi"]
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiEnabled = text.trim() === "enabled";
            }
        }
    }

    Process {
        id: updateNetworkName
        command: ["sh", "-c", "nmcli -t -f NAME,TYPE c show --active | awk -F: '$2 != \"loopback\" {print $1; exit}'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: { root.networkName = text.trim(); }
        }
    }

    readonly property var _escColonRe: /\\:/g
    readonly property var _placeholderRe: /___COLON___/g

    Process {
        id: getNetworks
        running: false
        command: ["nmcli", "-g", "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY", "d", "w"]
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                const PLACEHOLDER = "___COLON___";

                const allNetworks = text.trim().split("\n").map(n => {
                    const net = n.replace(root._escColonRe, PLACEHOLDER).split(":");
                    return {
                        active: net[0] === "yes",
                        strength: parseInt(net[1]) || 0,
                        frequency: parseInt(net[2]),
                        ssid: net[3] ? net[3].replace(root._placeholderRe, ":") : "",
                        bssid: net[4] ? net[4].replace(root._placeholderRe, ":") : "",
                        security: net[5] || ""
                    };
                }).filter(n => n.ssid && n.ssid.length > 0);

                // Derive active networkStrength directly from getNetworks (removes duplicate nmcli call)
                let activeStrength = 0;
                const networkMap = new Map();
                for (const network of allNetworks) {
                    if (network.active && network.strength > activeStrength) {
                        activeStrength = network.strength;
                    }
                    const existing = networkMap.get(network.ssid);
                    if (!existing || (network.active && !existing.active) || (!network.active && !existing.active && network.strength > existing.strength)) {
                        networkMap.set(network.ssid, network);
                    }
                }
                root.networkStrength = activeStrength;

                const oldNetworks = root.wifiNetworks;
                const oldBySsid = new Map();
                for (const oldNet of oldNetworks) {
                    if (oldNet && oldNet.ssid) oldBySsid.set(oldNet.ssid, oldNet);
                }

                const newNetworks = [];
                const keptSet = new Set();

                // Reuse existing objects where SSID matches (O(N))
                for (const network of networkMap.values()) {
                    const match = oldBySsid.get(network.ssid);
                    if (match) {
                        match.lastIpcObject = network;
                        newNetworks.push(match);
                        keptSet.add(match);
                    } else {
                        newNetworks.push(apComp.createObject(root, {
                            lastIpcObject: network
                        }));
                    }
                }

                // Destroy networks no longer seen
                for (const old of oldNetworks) {
                    if (!keptSet.has(old)) {
                        Qt.callLater(() => { if (old) old.destroy(); });
                    }
                }

                root.wifiNetworks = newNetworks;
            }
        }
    }

    Component {
        id: apComp
        WifiAccessPoint {}
    }
}
