import QtQuick
import ".."

QtObject {
    required property var lastIpcObject
    readonly property string ssid: lastIpcObject.ssid
    readonly property string bssid: lastIpcObject.bssid
    readonly property int strength: lastIpcObject.strength
    readonly property int frequency: lastIpcObject.frequency
    readonly property bool active: lastIpcObject.active
    readonly property string security: lastIpcObject.security
    readonly property string securityType: {
        const s = (security || "").toUpperCase();
        if (!s || s === "--") return "open";
        if (s.includes("802.1X")) return "enterprise";
        if (s.includes("WPA") || s.includes("SAE")) return "psk";
        if (s.includes("OWE")) return "owe";
        if (s.includes("WEP")) return "wep";
        return "psk";
    }
    readonly property bool isOpen: securityType === "open" || securityType === "owe"
    readonly property bool isEnterprise: securityType === "enterprise"
    readonly property bool isWep: securityType === "wep"
    readonly property bool isSecure: !isOpen

    readonly property string securityLabel: {
        switch (securityType) {
            case "open": return "Open";
            case "owe": return "Enhanced Open";
            case "enterprise": return "Enterprise (802.1X)";
            case "wep": return "WEP";
            default: {
                const s = (security || "").toUpperCase();
                if (s.includes("WPA3") || s.includes("SAE")) return s.includes("WPA2") ? "WPA2/WPA3" : "WPA3";
                if (s.includes("WPA2")) return "WPA2";
                return "WPA";
            }
        }
    }

    readonly property string band: {
        if (frequency >= 5925) return "6 GHz";
        if (frequency >= 4900) return "5 GHz";
        if (frequency > 0) return "2.4 GHz";
        return "";
    }

    property bool askingPassword: false

    readonly property bool isSaved: Network.savedConnections.includes(ssid)
    readonly property int priority: Network.savedPriorities[ssid] || 0
}
