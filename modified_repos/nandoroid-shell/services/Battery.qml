pragma Singleton

import "../core"
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

/**
 * Real battery service using UPower.
 * Exposes: available, percentage, isCharging, isPluggedIn, chargeState.
 * Low/critical thresholds driven by Config.
 */
Singleton {
    id: root
    
    // Find the actual battery device (usually battery_BAT0) for detailed stats
    readonly property var batteryDevice: {
        const devices = UPower.devices.values;
        for (let i = 0; i < devices.length; i++) {
            if (devices[i].isLaptopBattery) return devices[i];
        }
        return UPower.displayDevice;
    }

    property bool available: batteryDevice?.isLaptopBattery ?? false
    property var chargeState: batteryDevice?.state ?? UPowerDeviceState.Unknown
    property bool isCharging: chargeState == UPowerDeviceState.Charging
    property bool isPluggedIn: isCharging || chargeState == UPowerDeviceState.PendingCharge || chargeState == UPowerDeviceState.FullyCharged
    property real percentage: batteryDevice?.percentage ?? 1

    // New Stats for v1.2
    property real energyRate: batteryDevice?.changeRate ?? 0
    property real timeToEmpty: batteryDevice?.timeToEmpty ?? 0
    property real timeToFull: batteryDevice?.timeToFull ?? 0
    
    // Hardware Details — bind reactive UPower properties directly
    property string model: batteryDevice?.model ?? "Generic Battery"
    property real energy: batteryDevice?.energy ?? 0
    property real energyFull: batteryDevice?.energyCapacity ?? 0

    // Static details not exposed via UPowerDevice — one-shot fetch on startup
    property string vendor: "Unknown"
    property string technology: "Unknown"
    property real voltage: 0
    property real energyFullDesign: 0
    property string serial: "Not Available"
    property int cycles: 0

    property real health: {
        if (batteryDevice?.healthSupported) {
            const h = batteryDevice.healthPercentage;
            if (h === 0) return 0.01;
            if (h < 1) return h * 100;
            return h;
        }
        if (energyFullDesign > 0 && energyFull > 0) {
            return Math.min(100, (energyFull / energyFullDesign) * 100);
        }
        return 0;
    }

    // One-shot fetch for static details not on UPowerDevice
    Process {
        id: detailProc
        command: ["bash", "-c", "upower -i $(upower -e | grep 'battery' | head -n1)"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.split("\n");
                lines.forEach(line => {
                    const parts = line.split(":");
                    if (parts.length < 2) return;
                    const key = parts[0].trim();
                    const val = parts[1].trim();
                    if (key === "vendor") root.vendor = val;
                    if (key === "technology") root.technology = val;
                    if (key === "voltage") root.voltage = parseFloat(val);
                    if (key === "energy-full-design") root.energyFullDesign = parseFloat(val);
                    if (key === "serial") root.serial = val;
                    if (key === "charge-cycles") root.cycles = parseInt(val);
                });
            }
        }
    }

    onAvailableChanged: if (available) detailProc.running = true

    property bool isLow: available && (percentage <= Config.options.battery.low / 100)
    property bool isCritical: available && (percentage <= Config.options.battery.critical / 100)

    // Reactive threshold notifications (replaces battery-notifier.sh polling loop)
    property bool _notified100: false
    property bool _notified20: false
    property bool _notified10: false
    property bool _notifSeeded: false

    function _checkNotifications() {
        if (!root.available || !Config.ready || !root.batteryDevice || !root.batteryDevice.ready) return;
        if (root.chargeState === UPowerDeviceState.Unknown) return;
        const pct = Math.round(root.percentage * 100);
        const crit = Config.options.battery.critical ?? 10;
        const low = Config.options.battery.low ?? 20;
        if (!root._notifSeeded) {
            root._notifSeeded = true;
            root._notified100 = (pct >= 100);
            root._notified20 = (pct <= low);
            root._notified10 = (pct <= crit);
            return;
        }
        if (root.isCharging || root.chargeState == UPowerDeviceState.FullyCharged) {
            root._notified20 = false;
            root._notified10 = false;
            if (pct >= 100 && !root._notified100) {
                root._notified100 = true;
                Quickshell.execDetached(["notify-send", "-i", "battery-full-charged", "-u", "normal", "Batería", "La batería está al 100%."]);
            }
        } else if (root.chargeState === UPowerDeviceState.Discharging || root.chargeState === UPowerDeviceState.PendingDischarge) {
            root._notified100 = false;
            if (pct <= crit && !root._notified10) {
                root._notified10 = true;
                root._notified20 = true;
                Quickshell.execDetached(["notify-send", "-i", "battery-empty", "-u", "critical", "Batería muy baja", `Queda un ${pct}% de batería.`]);
            } else if (pct <= low && !root._notified20) {
                root._notified20 = true;
                Quickshell.execDetached(["notify-send", "-i", "battery-low", "-u", "normal", "Batería baja", `Queda un ${pct}% de batería.`]);
            }
        }
    }

    onPercentageChanged: _checkNotifications()
    onIsPluggedInChanged: _checkNotifications()
    onChargeStateChanged: _checkNotifications()

    Component.onCompleted: {
        if (available) detailProc.running = true;
        _checkNotifications();
    }

    // Material symbol for status bar
    property string materialSymbol: {
        if (!available) return "battery_unknown";
        if (isCharging) return "battery_charging_full";
        if (percentage > 0.95) return "battery_full";
        if (percentage > 0.80) return "battery_6_bar";
        if (percentage > 0.65) return "battery_5_bar";
        if (percentage > 0.50) return "battery_4_bar";
        if (percentage > 0.35) return "battery_3_bar";
        if (percentage > 0.20) return "battery_2_bar";
        if (percentage > 0.10) return "battery_1_bar";
        return "battery_alert";
    }

    // Percentage text for display
    property string percentageText: available ? `${Math.round(percentage * 100)}%` : ""
}
