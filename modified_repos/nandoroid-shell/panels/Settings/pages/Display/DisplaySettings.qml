import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import "."
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland

/**
 * Full-featured Display Settings page.
 * Orchestrates:
 * 1. Interactive Drag-and-Drop Monitor Layout Canvas (+ Identify, Snap, Quick Modes)
 * 2. Per-Monitor Configuration (Enable, Primary, Res, Hz, Scale, Orientation, Auto-Rotation, Pos, Mirror, VRR, 10-bit, Brightness)
 * 3. Permanent Workspace Assignment (1–10 → Monitor, Default, Persistent, Templates)
 * 4. Dedicated Display Presets (separate from theme presets, with hotplug auto-apply)
 * 5. UI Scaling (orientation-safe short-edge auto-scale)
 * 6. Eye Care (Night Light & Color Temperature)
 * Plus a sticky unsaved-changes bar and multi-screen Revert Confirmation overlay.
 */
Item {
    id: root
    implicitWidth: parent ? parent.width : 0
    implicitHeight: parent ? parent.height : 0

    // ── Staged State ──
    property var baseMonitors: ({})
    property var stagedMonitors: ({})
    property var baseWorkspaces: ({})
    property var stagedWorkspaces: ({})
    property var previousMonitors: ({})
    property bool revertActive: false
    property int revertCountdown: 15

    property string selectedMonitorName: ""

    readonly property var monitorList: DisplayService.allMonitors || []

    readonly property int enabledCount: {
        let count = 0;
        const m = root.stagedMonitors || {};
        for (const name in m) {
            if (m[name] && !m[name].disabled) count++;
        }
        return count;
    }

    readonly property string primaryMonitorName: {
        const m = root.stagedMonitors || {};
        let firstEnabled = "";
        for (const name in m) {
            const st = m[name];
            if (!st || st.disabled || (st.mirrorOf && st.mirrorOf !== "" && st.mirrorOf !== "none")) continue;
            if (firstEnabled === "") firstEnabled = name;
            if (Math.round(st.x || 0) === 0 && Math.round(st.y || 0) === 0) return name;
        }
        return firstEnabled;
    }

    readonly property var selectedMonitorInfo: {
        const list = root.monitorList;
        for (let i = 0; i < list.length; i++) {
            if (list[i].name === root.selectedMonitorName) return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property var selectedMonitorState: {
        const info = root.selectedMonitorInfo;
        if (!info) return null;
        return root.stagedMonitors ? (root.stagedMonitors[info.name] || null) : null;
    }

    function monitorDiffCount() {
        const base = root.baseMonitors || {};
        const staged = root.stagedMonitors || {};
        const keys = new Set(Object.keys(base).concat(Object.keys(staged)));
        let diffs = 0;
        const fields = ["disabled", "width", "height", "refreshRate", "x", "y", "scale", "transform", "mirrorOf", "vrr", "bitdepth"];
        for (const name of keys) {
            const b = base[name];
            const s = staged[name];
            if (!b || !s) { diffs++; continue; }
            for (let i = 0; i < fields.length; i++) {
                const f = fields[i];
                let bv = b[f];
                let sv = s[f];
                if (typeof bv === "number" || typeof sv === "number") {
                    if (Math.abs((Number(bv) || 0) - (Number(sv) || 0)) > 0.01) {
                        diffs++;
                        break;
                    }
                } else if (String(bv || "") !== String(sv || "")) {
                    diffs++;
                    break;
                }
            }
        }
        return diffs;
    }

    function workspaceDiffCount() {
        const base = root.baseWorkspaces || {};
        const staged = root.stagedWorkspaces || {};
        const keys = new Set(Object.keys(base).concat(Object.keys(staged)));
        let diffs = 0;
        for (const k of keys) {
            const b = base[k];
            const s = staged[k];
            if (!b && !s) continue;
            if (!b || !s) { diffs++; continue; }
            if (b.monitor !== s.monitor || !!b.isDefault !== !!s.isDefault || !!b.persistent !== !!s.persistent) {
                diffs++;
            }
        }
        return diffs;
    }

    readonly property int changedMonitorCount: root.monitorDiffCount()
    readonly property int changedWorkspaceCount: root.workspaceDiffCount()
    readonly property bool hasMonitorChanges: changedMonitorCount > 0
    readonly property bool hasWorkspaceChanges: changedWorkspaceCount > 0
    readonly property bool hasPendingChanges: hasMonitorChanges || hasWorkspaceChanges

    // ── Sync From Live Service ──
    function syncMonitorsFromService(force) {
        if (!force && root.hasMonitorChanges) return;
        const snap = DisplayService.snapshotCurrentMonitors();
        root.baseMonitors = DisplayService.cloneObj(snap);
        root.stagedMonitors = DisplayService.cloneObj(snap);
        // Ensure selected monitor still exists
        const names = Object.keys(snap);
        if (names.length > 0 && !snap[root.selectedMonitorName]) {
            const firstEnabled = names.find(n => !snap[n].disabled);
            root.selectedMonitorName = firstEnabled || names[0];
        }
    }

    function syncWorkspacesFromService(force) {
        if (!force && root.hasWorkspaceChanges) return;
        const rules = DisplayService.cloneObj(DisplayService.workspaceRules || {});
        root.baseWorkspaces = DisplayService.cloneObj(rules);
        root.stagedWorkspaces = DisplayService.cloneObj(rules);
    }

    Component.onCompleted: {
        DisplayService.refreshAll();
        syncMonitorsFromService(true);
        syncWorkspacesFromService(true);
    }

    Connections {
        target: DisplayService
        function onMonitorsRefreshed() {
            root.syncMonitorsFromService(false);
        }
        function onWorkspaceRulesRefreshed() {
            root.syncWorkspacesFromService(false);
        }
        function onPresetApplied() {
            // Delay slightly so refreshed live state becomes the new baseline
            presetSyncTimer.restart();
        }
    }

    Timer {
        id: presetSyncTimer
        interval: 750
        repeat: false
        onTriggered: {
            root.syncMonitorsFromService(true);
            root.syncWorkspacesFromService(true);
        }
    }

    // ── Staged Mutation Helpers ──
    function updateMonitorField(name, field, value) {
        const next = DisplayService.cloneObj(root.stagedMonitors);
        if (!next[name]) return;

        // Guard: never disable the last enabled monitor
        if (field === "disabled" && value === true && root.enabledCount <= 1) {
            SnackbarService.show(I18nService.tr("At least one display must remain enabled"));
            return;
        }

        next[name][field] = value;

        // When re-enabling a monitor, place it neatly beside existing monitors if it would overlap
        if (field === "disabled" && value === false) {
            const issues = DisplayService.detectLayoutIssues(next);
            if (issues.hasOverlap) {
                const arranged = DisplayService.autoArrangeLeftToRight(next, root.primaryMonitorName || name);
                root.stagedMonitors = arranged;
                return;
            }
        }

        // If disabling the monitor that others mirror, clear those mirror references
        if (field === "disabled" && value === true) {
            for (const other in next) {
                if (next[other].mirrorOf === name) next[other].mirrorOf = "";
            }
        }

        // When turning off mirroring, auto-arrange if it would overlap origin
        if (field === "mirrorOf" && value === "") {
            const issues = DisplayService.detectLayoutIssues(next);
            if (issues.hasOverlap) {
                root.stagedMonitors = DisplayService.autoArrangeLeftToRight(next, root.primaryMonitorName || "");
                return;
            }
        }

        root.stagedMonitors = next;
    }

    function setPrimaryMonitor(name) {
        const next = DisplayService.normalizePositions(root.stagedMonitors, name);
        root.stagedMonitors = next;
    }

    function placeRelative(name, direction) {
        const next = DisplayService.cloneObj(root.stagedMonitors);
        const cur = next[name];
        if (!cur) return;
        const anchorName = root.primaryMonitorName !== name
            ? root.primaryMonitorName
            : Object.keys(next).find(n => n !== name && !next[n].disabled && !next[n].mirrorOf);
        const anchor = anchorName ? next[anchorName] : null;
        if (!anchor) return;

        const aSz = DisplayService.logicalSize(anchor.width, anchor.height, anchor.scale, anchor.transform);
        const cSz = DisplayService.logicalSize(cur.width, cur.height, cur.scale, cur.transform);
        const ax = Math.round(anchor.x || 0);
        const ay = Math.round(anchor.y || 0);

        if (direction === "left") {
            cur.x = ax - cSz.width;
            cur.y = ay + Math.round((aSz.height - cSz.height) / 2);
        } else if (direction === "right") {
            cur.x = ax + aSz.width;
            cur.y = ay + Math.round((aSz.height - cSz.height) / 2);
        } else if (direction === "above") {
            cur.x = ax + Math.round((aSz.width - cSz.width) / 2);
            cur.y = ay - cSz.height;
        } else if (direction === "below") {
            cur.x = ax + Math.round((aSz.width - cSz.width) / 2);
            cur.y = ay + aSz.height;
        }
        root.stagedMonitors = next;
    }

    function quickArrange(mode) {
        if (mode === "auto") {
            root.stagedMonitors = DisplayService.autoArrangeLeftToRight(root.stagedMonitors, root.primaryMonitorName);
        } else if (mode === "normalize") {
            root.stagedMonitors = DisplayService.normalizePositions(root.stagedMonitors, root.primaryMonitorName);
        } else {
            root.stagedMonitors = DisplayService.alignMonitors(root.stagedMonitors, mode);
        }
    }

    function quickDisplayMode(mode) {
        const list = root.monitorList;
        if (list.length <= 1) return;
        const next = DisplayService.cloneObj(root.stagedMonitors);
        const internal = list.find(m => !!m.isInternal);
        const externals = list.filter(m => !m.isInternal);

        if (mode === "extend") {
            for (const name in next) {
                next[name].disabled = false;
                next[name].mirrorOf = "";
            }
            const prim = internal ? internal.name : list[0].name;
            root.stagedMonitors = DisplayService.autoArrangeLeftToRight(next, prim);
        } else if (mode === "mirror") {
            const source = (root.primaryMonitorName && next[root.primaryMonitorName]) ? root.primaryMonitorName : list[0].name;
            for (const name in next) {
                next[name].disabled = false;
                next[name].mirrorOf = (name === source) ? "" : source;
            }
            next[source].x = 0;
            next[source].y = 0;
            root.stagedMonitors = next;
        } else if (mode === "external" && externals.length > 0) {
            for (const name in next) {
                const isExt = externals.some(e => e.name === name);
                next[name].disabled = !isExt;
                next[name].mirrorOf = "";
            }
            root.stagedMonitors = DisplayService.autoArrangeLeftToRight(next, externals[0].name);
            root.selectedMonitorName = externals[0].name;
        } else if (mode === "internal" && internal) {
            for (const name in next) {
                next[name].disabled = (name !== internal.name);
                next[name].mirrorOf = "";
            }
            next[internal.name].x = 0;
            next[internal.name].y = 0;
            root.stagedMonitors = next;
            root.selectedMonitorName = internal.name;
        }
    }

    // ── Workspace Rule Helpers ──
    function toggleWorkspace(wsId, monName) {
        const next = DisplayService.cloneObj(root.stagedWorkspaces);
        const k = String(wsId);
        const cur = next[k];
        if (cur && cur.monitor === monName) {
            delete next[k];
        } else {
            // Preserve monitor's persistence preference if it already has rules
            let monPers = false;
            for (const id in next) {
                if (next[id].monitor === monName && next[id].persistent) {
                    monPers = true;
                    break;
                }
            }
            next[k] = { monitor: monName, isDefault: false, persistent: monPers };
        }
        root.stagedWorkspaces = next;
    }

    function setDefaultWorkspace(wsId, monName) {
        const next = DisplayService.cloneObj(root.stagedWorkspaces);
        const k = String(wsId);
        if (!next[k] || next[k].monitor !== monName) {
            next[k] = { monitor: monName, isDefault: true, persistent: true };
        }
        // Clear previous default on THIS monitor
        for (const id in next) {
            if (next[id].monitor === monName) {
                next[id].isDefault = (id === k);
            }
        }
        root.stagedWorkspaces = next;
    }

    function toggleMonitorPersistent(monName, persistent) {
        const next = DisplayService.cloneObj(root.stagedWorkspaces);
        for (const id in next) {
            if (next[id].monitor === monName) {
                next[id].persistent = !!persistent;
            }
        }
        root.stagedWorkspaces = next;
    }

    function applyWorkspaceTemplate(templateName) {
        const list = root.monitorList;
        if (list.length === 0) return;

        if (templateName === "clear_all") {
            root.stagedWorkspaces = ({});
            return;
        }
        if (templateName === "clear_selected") {
            const next = DisplayService.cloneObj(root.stagedWorkspaces);
            for (const id in next) {
                if (next[id].monitor === root.selectedMonitorName) delete next[id];
            }
            root.stagedWorkspaces = next;
            return;
        }

        const ordered = list.slice().sort((a, b) => {
            if (a.name === root.primaryMonitorName) return -1;
            if (b.name === root.primaryMonitorName) return 1;
            return a.x - b.x;
        });
        const next = {};

        if (templateName === "split") {
            const per = Math.ceil(10 / ordered.length);
            for (let ws = 1; ws <= 10; ws++) {
                const mIdx = Math.min(ordered.length - 1, Math.floor((ws - 1) / per));
                const isFirstForMon = ((ws - 1) % per) === 0;
                next[String(ws)] = {
                    monitor: ordered[mIdx].name,
                    isDefault: isFirstForMon,
                    persistent: true
                };
            }
        } else if (templateName === "primary_focus") {
            const prim = ordered[0].name;
            const sec = ordered.length > 1 ? ordered[1].name : prim;
            for (let ws = 1; ws <= 10; ws++) {
                const owner = ws <= 7 ? prim : sec;
                next[String(ws)] = {
                    monitor: owner,
                    isDefault: (ws === 1 || ws === 8),
                    persistent: true
                };
            }
        }
        root.stagedWorkspaces = next;
    }

    // ── Apply / Confirm / Revert / Discard ──
    function discardChanges() {
        root.syncMonitorsFromService(true);
        root.syncWorkspacesFromService(true);
        SnackbarService.show(I18nService.tr("Display changes discarded"));
    }

    function applyChanges() {
        if (!root.hasPendingChanges) return;

        // If only workspace rules changed, apply & save immediately without dimming/revert modal
        if (!root.hasMonitorChanges && root.hasWorkspaceChanges) {
            DisplayService.commitConfiguration(root.stagedMonitors, root.stagedWorkspaces, true);
            root.baseWorkspaces = DisplayService.cloneObj(root.stagedWorkspaces);
            SnackbarService.show(I18nService.tr("Workspace rules applied & saved"));
            return;
        }

        // Monitor changes: preview live WITHOUT writing to disk until confirmed
        root.previousMonitors = DisplayService.cloneObj(root.baseMonitors);
        DisplayService.applyLiveMonitors(root.stagedMonitors);
        root.revertCountdown = 15;
        root.revertActive = true;
    }

    function confirmChanges() {
        root.revertActive = false;
        DisplayService.commitConfiguration(root.stagedMonitors, root.stagedWorkspaces, true);
        root.baseMonitors = DisplayService.cloneObj(root.stagedMonitors);
        root.baseWorkspaces = DisplayService.cloneObj(root.stagedWorkspaces);
        SnackbarService.show(I18nService.tr("Display settings saved"));
    }

    function revertChanges() {
        root.revertActive = false;
        DisplayService.applyLiveMonitors(root.previousMonitors);
        root.stagedMonitors = DisplayService.cloneObj(root.previousMonitors);
        root.baseMonitors = DisplayService.cloneObj(root.previousMonitors);
        SnackbarService.show(I18nService.tr("Display settings reverted"));
    }

    Timer {
        id: revertTimer
        interval: 1000
        repeat: true
        running: root.revertActive
        onTriggered: {
            root.revertCountdown--;
            if (root.revertCountdown <= 0) {
                root.revertChanges();
            }
        }
    }

    // ── Main Scrollable Content ──
    Flickable {
        id: mainFlickable
        anchors.fill: parent
        interactive: !displayCanvas.pointerActive
        contentHeight: mainCol.implicitHeight + (root.hasPendingChanges ? 112 : 48) * Appearance.effectiveScale
        clip: true
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: mainCol
            width: Math.max(0, mainFlickable.width - (24 * Appearance.effectiveScale))
            spacing: 24 * Appearance.effectiveScale

            // ── Header ──
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Display")
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.family: Appearance.font.family.title
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: I18nService.tr("Arrange monitors with drag & drop, pin permanent workspaces, and manage display presets.")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }
            }

            // ── 1. Interactive Monitor Layout Canvas ──
            DisplayCanvas {
                id: displayCanvas
                monitors: root.monitorList
                stagedMonitors: root.stagedMonitors
                stagedWorkspaces: root.stagedWorkspaces
                selectedMonitorName: root.selectedMonitorName
                primaryMonitorName: root.primaryMonitorName
                onMonitorSelected: (name) => root.selectedMonitorName = name
                onMonitorMoved: (name, x, y) => {
                    const next = DisplayService.cloneObj(root.stagedMonitors);
                    if (!next[name]) return;
                    next[name].x = Math.round(x);
                    next[name].y = Math.round(y);
                    root.stagedMonitors = next;
                }
                onQuickArrangeRequested: (mode) => root.quickArrange(mode)
                onQuickDisplayModeRequested: (mode) => root.quickDisplayMode(mode)
                onRefreshRequested: DisplayService.refreshAll()
            }

            // ── 2. Selected Monitor Settings ──
            DisplayMonitorConfig {
                visible: root.selectedMonitorInfo !== null && root.selectedMonitorState !== null
                monitorInfo: root.selectedMonitorInfo
                monitorState: root.selectedMonitorState
                allMonitors: root.monitorList
                stagedMonitors: root.stagedMonitors
                enabledCount: root.enabledCount
                isPrimary: root.selectedMonitorName !== "" && root.selectedMonitorName === root.primaryMonitorName
                onFieldChanged: (name, field, value) => root.updateMonitorField(name, field, value)
                onSetPrimaryRequested: (name) => root.setPrimaryMonitor(name)
                onRelativePositionRequested: (name, dir) => root.placeRelative(name, dir)
            }

            // ── 3. Permanent Workspace Assignment ──
            DisplayWorkspaces {
                monitors: root.monitorList
                stagedMonitors: root.stagedMonitors
                stagedWorkspaces: root.stagedWorkspaces
                selectedMonitorName: root.selectedMonitorName
                onMonitorSelected: (name) => root.selectedMonitorName = name
                onWorkspaceToggleRequested: (wsId, monName) => root.toggleWorkspace(wsId, monName)
                onWorkspaceDefaultRequested: (wsId, monName) => root.setDefaultWorkspace(wsId, monName)
                onMonitorPersistentToggled: (monName, pers) => root.toggleMonitorPersistent(monName, pers)
                onWorkspaceTemplateRequested: (tmpl) => root.applyWorkspaceTemplate(tmpl)
            }

            // ── 4. Separate Display Presets ──
            DisplayPresets {
                stagedMonitors: root.stagedMonitors
                stagedWorkspaces: root.stagedWorkspaces
            }

            // ── 5. UI Scaling Section ──
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale

                SearchHandler {
                    searchString: "UI Scaling"
                    aliases: ["Automatic Scaling", "Manual Scale", "Interface Size", "DPI"]
                }

                RowLayout {
                    spacing: 10 * Appearance.effectiveScale
                    Layout.bottomMargin: 8 * Appearance.effectiveScale
                    MaterialSymbol {
                        text: "straighten"
                        iconSize: 22 * Appearance.effectiveScale
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        text: I18nService.tr("UI Scaling")
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.family: Appearance.font.family.title
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnLayer1
                        Layout.fillWidth: true
                    }
                }

                // Auto Scale Toggle
                SegmentedWrapper {
                    id: autoScaleCard
                    Layout.fillWidth: true
                    implicitHeight: Math.max(64 * Appearance.effectiveScale, autoScaleRow.implicitHeight + 16 * Appearance.effectiveScale)
                    orientation: Qt.Vertical
                    color: Appearance.m3colors.m3surfaceContainerHigh

                    RippleButton {
                        anchors.fill: parent
                        colBackground: Appearance.m3colors.m3surfaceContainerHigh
                        colBackgroundHover: Appearance.m3colors.m3surfaceContainerHigh
                        buttonRadius: 0
                        topLeftRadius: autoScaleCard.rTopLeft
                        topRightRadius: autoScaleCard.rTopRight
                        bottomLeftRadius: autoScaleCard.rBottomLeft
                        bottomRightRadius: autoScaleCard.rBottomRight
                        onClicked: {
                            if (Config.ready && Config.options.appearance) {
                                Config.options.appearance.autoScale = !Config.options.appearance.autoScale;
                                Appearance.updateScale();
                            }
                        }
                    }

                    RowLayout {
                        id: autoScaleRow
                        anchors.fill: parent
                        anchors.leftMargin: 16 * Appearance.effectiveScale
                        anchors.rightMargin: 16 * Appearance.effectiveScale
                        spacing: 14 * Appearance.effectiveScale

                        MaterialSymbol {
                            text: "fit_screen"
                            iconSize: 22 * Appearance.effectiveScale
                            color: Appearance.colors.colPrimary
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2 * Appearance.effectiveScale
                            StyledText {
                                text: I18nService.tr("Automatic Scaling")
                                color: Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: I18nService.tr("Orientation-safe (uses short edge so portrait rotation won't blow up UI)")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                wrapMode: Text.WordWrap
                            }
                        }
                        AndroidToggle {
                            checked: Config.ready && Config.options.appearance ? Config.options.appearance.autoScale : true
                            onToggled: {
                                if (Config.ready && Config.options.appearance) {
                                    Config.options.appearance.autoScale = !Config.options.appearance.autoScale;
                                    Appearance.updateScale();
                                }
                            }
                        }
                    }
                }

                // Manual Scale Stepper
                SegmentedWrapper {
                    Layout.fillWidth: true
                    implicitHeight: Math.max(60 * Appearance.effectiveScale, manualScaleRow.implicitHeight + 16 * Appearance.effectiveScale)
                    orientation: Qt.Vertical
                    color: Appearance.m3colors.m3surfaceContainerHigh

                    enabled: Config.ready && Config.options.appearance ? !Config.options.appearance.autoScale : false
                    opacity: enabled ? 1 : 0.5
                    Behavior on opacity { NumberAnimation { duration: 200 } }

                    RowLayout {
                        id: manualScaleRow
                        anchors.fill: parent
                        anchors.leftMargin: 16 * Appearance.effectiveScale
                        anchors.rightMargin: 16 * Appearance.effectiveScale
                        spacing: 14 * Appearance.effectiveScale

                        MaterialSymbol {
                            text: "tune"
                            iconSize: 22 * Appearance.effectiveScale
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: I18nService.tr("Manual Scale")
                            color: Appearance.colors.colOnLayer1
                            Layout.fillWidth: true
                        }
                        StyledStepper {
                            from: 0.5
                            to: 2.0
                            stepSize: 0.05
                            displayFactor: 100
                            decimals: 0
                            suffix: "%"
                            value: Config.ready && Config.options.appearance ? Config.options.appearance.globalScale : 1.0
                            onValueChanged: {
                                if (Config.ready && Config.options.appearance) {
                                    Config.options.appearance.globalScale = value;
                                    Appearance.updateScale();
                                }
                            }
                        }
                    }
                }
            }

            // ── 6. Eye Care Section ──
            DisplayEyeCare { Layout.fillWidth: true }

            Item { Layout.preferredHeight: 16 * Appearance.effectiveScale }
        }
    }

    // ── Sticky Floating Unsaved Changes Bar ──
    Rectangle {
        id: dirtyBar
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: root.hasPendingChanges ? 16 * Appearance.effectiveScale : -80 * Appearance.effectiveScale
        width: Math.min(parent.width - 32 * Appearance.effectiveScale, Math.max(320 * Appearance.effectiveScale, dirtyRow.implicitWidth + 32 * Appearance.effectiveScale))
        height: 54 * Appearance.effectiveScale
        radius: 27 * Appearance.effectiveScale
        color: Appearance.m3colors.m3surfaceContainerHighest
        border.width: 1
        border.color: Appearance.colors.colPrimary
        opacity: root.hasPendingChanges ? 1.0 : 0.0
        visible: opacity > 0.01
        z: 50

        Behavior on anchors.bottomMargin { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 180 } }

        StyledRectangularShadow {
            target: dirtyBar
            radius: dirtyBar.radius
            color: Qt.rgba(0, 0, 0, 0.35)
            z: -1
        }

        RowLayout {
            id: dirtyRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 10 * Appearance.effectiveScale
            spacing: 10 * Appearance.effectiveScale

            MaterialSymbol {
                text: "pending_actions"
                iconSize: 20 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    const parts = [];
                    if (root.changedMonitorCount > 0) parts.push(`${root.changedMonitorCount} monitor`);
                    if (root.changedWorkspaceCount > 0) parts.push(`${root.changedWorkspaceCount} ws`);
                    return I18nService.tr("Unsaved: ") + parts.join(" · ");
                }
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.m3colors.m3onSurface
                elide: Text.ElideRight
            }

            RippleButton {
                implicitHeight: 36 * Appearance.effectiveScale
                implicitWidth: discText.implicitWidth + 20 * Appearance.effectiveScale
                buttonRadius: 18 * Appearance.effectiveScale
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.discardChanges()
                contentItem: StyledText {
                    id: discText
                    text: I18nService.tr("Discard")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: Appearance.colors.colSubtext
                }
            }

            RippleButton {
                implicitHeight: 36 * Appearance.effectiveScale
                implicitWidth: appText.implicitWidth + 24 * Appearance.effectiveScale
                buttonRadius: 18 * Appearance.effectiveScale
                colBackground: Appearance.colors.colPrimary
                onClicked: root.applyChanges()
                contentItem: StyledText {
                    id: appText
                    text: I18nService.tr("Apply Changes")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    // ── Multi-Screen Revert Confirmation Overlay ──
    // Shown on EVERY active monitor so you can never be stranded if one screen goes black.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: revertWin
            required property var modelData
            screen: modelData

            visible: root.revertActive
            color: "transparent"

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "nandoroid:displayrevert"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            exclusionMode: ExclusionMode.Ignore

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: {}
            }

            Rectangle {
                anchors.fill: parent
                color: Appearance.colors.colScrim
                opacity: root.revertActive ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }

            Rectangle {
                id: modal
                anchors.centerIn: parent
                width: Math.min(revertWin.width - 32 * Appearance.effectiveScale, 390 * Appearance.effectiveScale)
                height: contentCol.implicitHeight + 48 * Appearance.effectiveScale
                radius: Appearance.rounding.card
                color: Appearance.m3colors.m3surfaceContainerHigh

                StyledRectangularShadow {
                    target: modal
                    radius: modal.radius
                    offset: Qt.vector2d(0, 8 * Appearance.effectiveScale)
                    blur: 20 * Appearance.effectiveScale
                    color: Qt.rgba(0, 0, 0, 0.35)
                    z: -1
                }

                ColumnLayout {
                    id: contentCol
                    anchors.centerIn: parent
                    width: parent.width - 48 * Appearance.effectiveScale
                    spacing: 20 * Appearance.effectiveScale

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: "monitor"
                        iconSize: 34 * Appearance.effectiveScale
                        color: Appearance.colors.colPrimary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8 * Appearance.effectiveScale

                        StyledText {
                            Layout.fillWidth: true
                            text: I18nService.tr("Keep these display settings?")
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.family: Appearance.font.family.title
                            font.weight: Font.Medium
                            horizontalAlignment: Text.AlignHCenter
                            color: Appearance.m3colors.m3onSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: I18nService.tr("Reverting automatically in ") + root.revertCountdown + I18nService.tr(" seconds.")
                            font.pixelSize: Appearance.font.pixelSize.small
                            horizontalAlignment: Text.AlignHCenter
                            color: Appearance.m3colors.m3onSurfaceVariant
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 8 * Appearance.effectiveScale
                        spacing: 12 * Appearance.effectiveScale

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            implicitHeight: 40 * Appearance.effectiveScale
                            implicitWidth: 100 * Appearance.effectiveScale
                            buttonRadius: Appearance.rounding.button
                            buttonText: I18nService.tr("Revert")
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colText: Appearance.m3colors.m3onSurface
                            onClicked: root.revertChanges()
                        }

                        RippleButton {
                            implicitHeight: 40 * Appearance.effectiveScale
                            implicitWidth: 132 * Appearance.effectiveScale
                            buttonRadius: Appearance.rounding.button
                            buttonText: I18nService.tr("Keep changes")
                            colBackground: Appearance.colors.colPrimary
                            colText: Appearance.colors.colOnPrimary
                            onClicked: root.confirmChanges()
                        }
                    }
                }
            }
        }
    }
}
