import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

/**
 * Interactive Drag-and-Drop Monitor Layout Canvas.
 * Uses true logical dimensions (width/scale, rotated for 90°/270°),
 * freezes viewport scale while dragging, provides magnetic edge/center snapping
 * with live guide lines, overlap/gap detection, disabled monitor tray,
 * and quick arrangement / multi-monitor mode bars.
 */
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 10 * Appearance.effectiveScale

    property var monitors: []
    property var stagedMonitors: ({})
    property var stagedWorkspaces: ({})
    property string selectedMonitorName: ""
    property string primaryMonitorName: ""

    signal monitorSelected(string name)
    signal monitorMoved(string name, int x, int y)
    signal quickArrangeRequested(string mode)       // "auto" | "top" | "center" | "bottom" | "normalize"
    signal quickDisplayModeRequested(string mode)   // "extend" | "mirror" | "external" | "internal"
    signal refreshRequested()

    SearchHandler {
        searchString: "Monitor Layout"
        aliases: ["Display Layout", "Arrangement", "Drag and Drop", "Identify", "Extend", "Mirror", "External Only", "Laptop Only"]
    }

    // ── Drag State (Freezes viewport scale/offset while dragging so canvas never jumps!) ──
    property bool isDragging: false
    property bool _tilePressed: false
    readonly property bool pointerActive: root.isDragging || root._tilePressed
    property string draggingName: ""
    property int dragPreviewX: 0
    property int dragPreviewY: 0
    property bool dragSnappedX: false
    property bool dragSnappedY: false
    property real frozenVizScale: 0.1
    property real frozenOffsetX: 0
    property real frozenOffsetY: 0
    property var snapGuideLines: [] // [{ orientation: "v"|"h", pos: logicalCoord }]

    readonly property var activeMonitors: {
        const list = [];
        const src = root.monitors || [];
        for (let i = 0; i < src.length; i++) {
            const name = src[i].name;
            const st = root.stagedMonitors ? root.stagedMonitors[name] : null;
            if (!st) continue;
            if (st.disabled) continue;
            if (st.mirrorOf && st.mirrorOf !== "" && st.mirrorOf !== "none") continue;
            const sz = DisplayService.logicalSize(st.width, st.height, st.scale, st.transform);
            list.push({
                index: i,
                name: name,
                info: src[i],
                state: st,
                x: Math.round(st.x || 0),
                y: Math.round(st.y || 0),
                logW: sz.width,
                logH: sz.height
            });
        }
        return list;
    }

    readonly property var disabledMonitors: {
        const list = [];
        const src = root.monitors || [];
        for (let i = 0; i < src.length; i++) {
            const name = src[i].name;
            const st = root.stagedMonitors ? root.stagedMonitors[name] : null;
            if (st && st.disabled) list.push({ index: i, name: name, info: src[i], state: st });
        }
        return list;
    }

    readonly property var mirroredMonitorsMap: {
        const map = {};
        const src = root.monitors || [];
        for (let i = 0; i < src.length; i++) {
            const name = src[i].name;
            const st = root.stagedMonitors ? root.stagedMonitors[name] : null;
            if (st && !st.disabled && st.mirrorOf && st.mirrorOf !== "" && st.mirrorOf !== "none") {
                if (!map[st.mirrorOf]) map[st.mirrorOf] = [];
                map[st.mirrorOf].push(name);
            }
        }
        return map;
    }

    readonly property var workspacesByMonitor: {
        const map = {};
        const rules = root.stagedWorkspaces || {};
        const ids = Object.keys(rules).map(k => parseInt(k)).filter(n => !isNaN(n)).sort((a, b) => a - b);
        for (let i = 0; i < ids.length; i++) {
            const r = rules[String(ids[i])];
            if (!r || !r.monitor) continue;
            if (!map[r.monitor]) map[r.monitor] = [];
            map[r.monitor].push(ids[i]);
        }
        return map;
    }

    readonly property var layoutIssues: DisplayService.detectLayoutIssues(root.stagedMonitors || {})

    function hasExternalMonitor() {
        return (root.monitors || []).some(m => !m.isInternal);
    }

    function hasInternalMonitor() {
        return (root.monitors || []).some(m => !!m.isInternal);
    }

    // ── Header + Toolbar ──
    Flow {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale

        RowLayout {
            spacing: 10 * Appearance.effectiveScale
            height: 36 * Appearance.effectiveScale

            MaterialSymbol {
                text: "layers"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }
            StyledText {
                text: {
                    const count = (root.monitors || []).length;
                    let base = I18nService.tr("Monitor Layout");
                    if (count > 0) base += ` (${count})`;
                    return base;
                }
                font.pixelSize: Appearance.font.pixelSize.large
                font.family: Appearance.font.family.title
                font.weight: Font.Medium
                color: Appearance.colors.colOnLayer1
            }
        }

        Item {
            width: Math.max(8 * Appearance.effectiveScale, parent.width - 280 * Appearance.effectiveScale - toolbarFlow.implicitWidth)
            height: 1
            visible: parent.width > 560 * Appearance.effectiveScale
        }

        Flow {
            id: toolbarFlow
            spacing: 6 * Appearance.effectiveScale

            SegmentedButton {
                iconName: "badge"
                iconSize: 16 * Appearance.effectiveScale
                buttonText: I18nService.tr("Identify")
                colInactive: Appearance.m3colors.m3surfaceContainerHigh
                leftPadding: 12 * Appearance.effectiveScale
                rightPadding: 12 * Appearance.effectiveScale
                implicitHeight: 34 * Appearance.effectiveScale
                onClicked: DisplayService.identifyMonitors()
            }

            SegmentedButton {
                iconName: "auto_fix_high"
                iconSize: 16 * Appearance.effectiveScale
                buttonText: I18nService.tr("Auto")
                colInactive: Appearance.m3colors.m3surfaceContainerHigh
                leftPadding: 12 * Appearance.effectiveScale
                rightPadding: 12 * Appearance.effectiveScale
                implicitHeight: 34 * Appearance.effectiveScale
                visible: root.activeMonitors.length > 1
                onClicked: root.quickArrangeRequested("auto")
            }

            Row {
                spacing: 2 * Appearance.effectiveScale
                visible: root.activeMonitors.length > 1

                SegmentedButton {
                    iconName: "align_vertical_top"
                    iconSize: 16 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerHigh
                    leftPadding: 8 * Appearance.effectiveScale
                    rightPadding: 8 * Appearance.effectiveScale
                    implicitHeight: 34 * Appearance.effectiveScale
                    onClicked: root.quickArrangeRequested("top")
                    StyledToolTip { text: I18nService.tr("Align tops") }
                }
                SegmentedButton {
                    iconName: "align_vertical_center"
                    iconSize: 16 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerHigh
                    leftPadding: 8 * Appearance.effectiveScale
                    rightPadding: 8 * Appearance.effectiveScale
                    implicitHeight: 34 * Appearance.effectiveScale
                    onClicked: root.quickArrangeRequested("center")
                    StyledToolTip { text: I18nService.tr("Align centers") }
                }
                SegmentedButton {
                    iconName: "align_vertical_bottom"
                    iconSize: 16 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerHigh
                    leftPadding: 8 * Appearance.effectiveScale
                    rightPadding: 8 * Appearance.effectiveScale
                    implicitHeight: 34 * Appearance.effectiveScale
                    onClicked: root.quickArrangeRequested("bottom")
                    StyledToolTip { text: I18nService.tr("Align bottoms") }
                }
            }

            SegmentedButton {
                iconName: "refresh"
                iconSize: 16 * Appearance.effectiveScale
                colInactive: Appearance.m3colors.m3surfaceContainerHigh
                leftPadding: 9 * Appearance.effectiveScale
                rightPadding: 9 * Appearance.effectiveScale
                implicitHeight: 34 * Appearance.effectiveScale
                onClicked: root.refreshRequested()
                StyledToolTip { text: I18nService.tr("Refresh monitors") }
            }
        }
    }

    // ── Canvas Card ──
    SegmentedWrapper {
        id: canvasCard
        Layout.fillWidth: true
        implicitHeight: Math.max(280 * Appearance.effectiveScale, Math.min(370 * Appearance.effectiveScale, root.width * 0.44))
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh
        smallRadius: 8 * Appearance.effectiveScale
        fullRadius: 20 * Appearance.effectiveScale
        forcePill: true

        // Subtle grid background
        Canvas {
            id: gridBg
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.strokeStyle = Appearance.m3colors.m3outlineVariant;
                ctx.lineWidth = 1;
                ctx.globalAlpha = 0.14;
                const step = Math.max(24, Math.round(36 * Appearance.effectiveScale));
                for (let x = 0; x <= width; x += step) {
                    ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, height); ctx.stroke();
                }
                for (let y = 0; y <= height; y += step) {
                    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(width, y); ctx.stroke();
                }
            }
        }

        // Empty state
        ColumnLayout {
            anchors.centerIn: parent
            visible: root.activeMonitors.length === 0
            spacing: 8 * Appearance.effectiveScale

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "monitor_off"
                iconSize: 36 * Appearance.effectiveScale
                color: Appearance.colors.colSubtext
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: I18nService.tr("No active monitors detected")
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.normal
            }
        }

        // Interactive Stage
        Item {
            id: stage
            anchors.fill: parent
            anchors.topMargin: 24 * Appearance.effectiveScale
            anchors.leftMargin: 28 * Appearance.effectiveScale
            anchors.rightMargin: 28 * Appearance.effectiveScale
            anchors.bottomMargin: (root.layoutIssues.hasOverlap || root.layoutIssues.hasGaps ? 52 : 28) * Appearance.effectiveScale
            clip: true

            readonly property var liveBounds: {
                const list = root.activeMonitors;
                if (list.length === 0) return { minX: 0, minY: 0, width: 1920, height: 1080 };
                let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
                for (let i = 0; i < list.length; i++) {
                    const m = list[i];
                    minX = Math.min(minX, m.x);
                    minY = Math.min(minY, m.y);
                    maxX = Math.max(maxX, m.x + m.logW);
                    maxY = Math.max(maxY, m.y + m.logH);
                }
                return { minX, minY, width: Math.max(100, maxX - minX), height: Math.max(100, maxY - minY) };
            }

            readonly property real computedVizScale: {
                const padFactor = root.activeMonitors.length > 1 ? 0.78 : 0.72;
                const sx = (stage.width * padFactor) / liveBounds.width;
                const sy = (stage.height * padFactor) / liveBounds.height;
                return Math.max(0.03, Math.min(0.24 * Appearance.effectiveScale, Math.min(sx, sy)));
            }

            readonly property real computedOffsetX: (stage.width - liveBounds.width * computedVizScale) / 2 - liveBounds.minX * computedVizScale
            readonly property real computedOffsetY: (stage.height - liveBounds.height * computedVizScale) / 2 - liveBounds.minY * computedVizScale

            readonly property real vizScale: root.isDragging ? root.frozenVizScale : computedVizScale
            readonly property real offsetX: root.isDragging ? root.frozenOffsetX : computedOffsetX
            readonly property real offsetY: root.isDragging ? root.frozenOffsetY : computedOffsetY

            // Live Snap Guide Lines
            Canvas {
                id: snapCanvas
                anchors.fill: parent
                z: 50
                visible: root.isDragging && root.snapGuideLines.length > 0
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const lines = root.snapGuideLines || [];
                    if (lines.length === 0) return;

                    ctx.save();
                    ctx.strokeStyle = Appearance.colors.colPrimary;
                    ctx.lineWidth = Math.max(1.5, 2 * Appearance.effectiveScale);
                    ctx.setLineDash([6 * Appearance.effectiveScale, 4 * Appearance.effectiveScale]);

                    for (let i = 0; i < lines.length; i++) {
                        const ln = lines[i];
                        ctx.beginPath();
                        if (ln.orientation === "v") {
                            const px = ln.pos * stage.vizScale + stage.offsetX;
                            ctx.moveTo(px, 0);
                            ctx.lineTo(px, height);
                        } else {
                            const py = ln.pos * stage.vizScale + stage.offsetY;
                            ctx.moveTo(0, py);
                            ctx.lineTo(width, py);
                        }
                        ctx.stroke();
                    }
                    ctx.restore();
                }
            }

            // Compute magnetic snapping in logical coordinates
            function computeSnap(dragName, rawX, rawY, w, h) {
                const threshold = Math.max(40, Math.round(18 / Math.max(0.02, stage.vizScale)));
                let bestX = rawX, bestY = rawY;
                let bestDX = threshold + 1, bestDY = threshold + 1;
                let guideX = null, guideY = null;

                const others = root.activeMonitors.filter(m => m.name !== dragName);
                for (let i = 0; i < others.length; i++) {
                    const o = others[i];
                    const oL = o.x, oR = o.x + o.logW, oCX = o.x + o.logW / 2;
                    const oT = o.y, oB = o.y + o.logH, oCY = o.y + o.logH / 2;

                    // Vertical edge / alignment candidates
                    const xPairs = [
                        { target: oR, candidate: rawX, snapTo: oR },              // Left edge → sibling right edge
                        { target: oL, candidate: rawX + w, snapTo: oL - w },      // Right edge → sibling left edge
                        { target: oL, candidate: rawX, snapTo: oL },              // Left → Left
                        { target: oR, candidate: rawX + w, snapTo: oR - w },      // Right → Right
                        { target: oCX, candidate: rawX + w / 2, snapTo: oCX - w / 2 } // CenterX → CenterX
                    ];
                    for (let k = 0; k < xPairs.length; k++) {
                        const d = Math.abs(xPairs[k].candidate - xPairs[k].target);
                        if (d <= threshold && d < bestDX) {
                            bestDX = d;
                            bestX = Math.round(xPairs[k].snapTo);
                            guideX = { orientation: "v", pos: xPairs[k].target };
                        }
                    }

                    // Horizontal edge / alignment candidates
                    const yPairs = [
                        { target: oB, candidate: rawY, snapTo: oB },              // Top edge → sibling bottom edge
                        { target: oT, candidate: rawY + h, snapTo: oT - h },      // Bottom edge → sibling top edge
                        { target: oT, candidate: rawY, snapTo: oT },              // Top → Top
                        { target: oB, candidate: rawY + h, snapTo: oB - h },      // Bottom → Bottom
                        { target: oCY, candidate: rawY + h / 2, snapTo: oCY - h / 2 } // CenterY → CenterY
                    ];
                    for (let k = 0; k < yPairs.length; k++) {
                        const d = Math.abs(yPairs[k].candidate - yPairs[k].target);
                        if (d <= threshold && d < bestDY) {
                            bestDY = d;
                            bestY = Math.round(yPairs[k].snapTo);
                            guideY = { orientation: "h", pos: yPairs[k].target };
                        }
                    }
                }

                const guides = [];
                if (guideX) guides.push(guideX);
                if (guideY) guides.push(guideY);
                return {
                    x: bestX,
                    y: bestY,
                    snappedX: !!guideX,
                    snappedY: !!guideY,
                    guides: guides
                };
            }

            // Monitor Tiles
            Repeater {
                model: root.activeMonitors
                delegate: Rectangle {
                    id: tile
                    required property var modelData

                    readonly property bool isSelected: root.selectedMonitorName === modelData.name
                    readonly property bool isPrimary: root.primaryMonitorName === modelData.name
                    readonly property bool isBeingDragged: root.isDragging && root.draggingName === modelData.name
                    readonly property bool isRotated: DisplayService.isRotated(modelData.state.transform)
                    readonly property var boundWs: root.workspacesByMonitor[modelData.name] || []
                    readonly property var mirrors: root.mirroredMonitorsMap[modelData.name] || []

                    readonly property real logicalX: isBeingDragged ? root.dragPreviewX : modelData.x
                    readonly property real logicalY: isBeingDragged ? root.dragPreviewY : modelData.y

                    width: Math.max(48 * Appearance.effectiveScale, modelData.logW * stage.vizScale)
                    height: Math.max(40 * Appearance.effectiveScale, modelData.logH * stage.vizScale)
                    x: logicalX * stage.vizScale + stage.offsetX
                    y: logicalY * stage.vizScale + stage.offsetY
                    z: isBeingDragged ? 40 : (isSelected ? 20 : 10)

                    radius: Math.min(18 * Appearance.effectiveScale, Math.min(width, height) * 0.22)
                    color: isSelected ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerLow
                    border.width: Math.max(1.5, (isBeingDragged ? 3 : (isSelected ? 2.5 : 1.5)) * Appearance.effectiveScale)
                    border.color: isBeingDragged
                        ? Appearance.colors.colTertiary
                        : (isSelected ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3outline)
                    opacity: isBeingDragged ? 0.94 : 1.0

                    Behavior on x { enabled: !root.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !root.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on width { enabled: !root.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on height { enabled: !root.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 180 } }

                    // Top-left primary badge & rotation badge
                    Row {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: 7 * Appearance.effectiveScale
                        spacing: 4 * Appearance.effectiveScale
                        visible: tile.width > 95 * Appearance.effectiveScale && tile.height > 65 * Appearance.effectiveScale

                        Rectangle {
                            visible: tile.isPrimary
                            width: 18 * Appearance.effectiveScale
                            height: 18 * Appearance.effectiveScale
                            radius: 9 * Appearance.effectiveScale
                            color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "star"
                                fill: 1
                                iconSize: 12 * Appearance.effectiveScale
                                color: tile.isSelected ? Appearance.colors.colPrimary : Appearance.colors.colOnPrimary
                            }
                        }

                        Rectangle {
                            visible: tile.isRotated
                            implicitWidth: rotBadgeText.implicitWidth + 8 * Appearance.effectiveScale
                            implicitHeight: 18 * Appearance.effectiveScale
                            radius: 9 * Appearance.effectiveScale
                            color: tile.isSelected
                                ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.2)
                                : Appearance.colors.colSecondaryContainer

                            StyledText {
                                id: rotBadgeText
                                anchors.centerIn: parent
                                text: ((parseInt(modelData.state.transform) || 0) % 4) * 90 + "°"
                                font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                                font.weight: Font.DemiBold
                                color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        Rectangle {
                            visible: tile.mirrors.length > 0
                            implicitWidth: mirBadgeText.implicitWidth + 8 * Appearance.effectiveScale
                            implicitHeight: 18 * Appearance.effectiveScale
                            radius: 9 * Appearance.effectiveScale
                            color: tile.isSelected
                                ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.2)
                                : Appearance.colors.colTertiaryContainer

                            StyledText {
                                id: mirBadgeText
                                anchors.centerIn: parent
                                text: I18nService.tr("Mirrored")
                                font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                                font.weight: Font.DemiBold
                                color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnTertiaryContainer
                            }
                        }
                    }

                    // Center label content
                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.max(0, tile.width - 14 * Appearance.effectiveScale)
                        spacing: 2 * Appearance.effectiveScale

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.info.isInternal ? "laptop_mac" : "monitor"
                            iconSize: Math.min(24 * Appearance.effectiveScale, tile.height * 0.30)
                            color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3onSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData.name
                            font.pixelSize: tile.width > 120 * Appearance.effectiveScale
                                ? Appearance.font.pixelSize.normal
                                : Appearance.font.pixelSize.small
                            font.family: Appearance.font.family.title
                            font.weight: Font.DemiBold
                            color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3onSurface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            visible: tile.height > 78 * Appearance.effectiveScale && tile.width > 105 * Appearance.effectiveScale
                            text: `${modelData.state.width}×${modelData.state.height} · ${Math.round(modelData.state.refreshRate)}Hz · ${Math.round(modelData.state.scale * 100)}%`
                            font.pixelSize: Math.round(10 * Appearance.effectiveScale)
                            font.family: Appearance.font.family.numbers
                            color: tile.isSelected
                                ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.85)
                                : Appearance.colors.colSubtext
                            elide: Text.ElideRight
                        }

                        // Mini permanently assigned workspace pills
                        Flow {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: Math.max(0, tile.width - 16 * Appearance.effectiveScale)
                            Layout.topMargin: 3 * Appearance.effectiveScale
                            spacing: 3 * Appearance.effectiveScale
                            visible: tile.boundWs.length > 0 && tile.height > 105 * Appearance.effectiveScale && tile.width > 96 * Appearance.effectiveScale

                            Repeater {
                                model: tile.boundWs.slice(0, 6)
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 16 * Appearance.effectiveScale
                                    height: 16 * Appearance.effectiveScale
                                    radius: 5 * Appearance.effectiveScale
                                    color: tile.isSelected
                                        ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.22)
                                        : Appearance.colors.colPrimaryContainer

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: String(modelData)
                                        font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                                        font.weight: Font.DemiBold
                                        color: tile.isSelected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnPrimaryContainer
                                    }
                                }
                            }
                        }
                    }

                    // Drag & Select MouseArea
                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                        property real startSceneX: 0
                        property real startSceneY: 0
                        property int startLogicalX: 0
                        property int startLogicalY: 0
                        property bool movedPastThreshold: false

                        onPressed: (mouse) => {
                            mouse.accepted = true;
                            root._tilePressed = true;
                            root.monitorSelected(tile.modelData.name);
                            const p = tileMouse.mapToItem(stage, mouse.x, mouse.y);
                            startSceneX = p.x;
                            startSceneY = p.y;
                            startLogicalX = tile.modelData.x;
                            startLogicalY = tile.modelData.y;
                            movedPastThreshold = false;
                        }

                        onPositionChanged: (mouse) => {
                            if (!pressed) return;
                            const p = tileMouse.mapToItem(stage, mouse.x, mouse.y);
                            const dxPx = p.x - startSceneX;
                            const dyPx = p.y - startSceneY;

                            if (!movedPastThreshold) {
                                if (Math.abs(dxPx) + Math.abs(dyPx) < 4) return;
                                movedPastThreshold = true;
                                if (root.activeMonitors.length > 1) {
                                    root.frozenVizScale = stage.computedVizScale;
                                    root.frozenOffsetX = stage.computedOffsetX;
                                    root.frozenOffsetY = stage.computedOffsetY;
                                    root.draggingName = tile.modelData.name;
                                    root.dragPreviewX = startLogicalX;
                                    root.dragPreviewY = startLogicalY;
                                    root.isDragging = true;
                                }
                            }

                            if (!root.isDragging) return;
                            const rawX = Math.round(startLogicalX + dxPx / Math.max(0.02, root.frozenVizScale));
                            const rawY = Math.round(startLogicalY + dyPx / Math.max(0.02, root.frozenVizScale));
                            const snap = stage.computeSnap(tile.modelData.name, rawX, rawY, tile.modelData.logW, tile.modelData.logH);
                            root.dragPreviewX = snap.x;
                            root.dragPreviewY = snap.y;
                            root.dragSnappedX = snap.snappedX;
                            root.dragSnappedY = snap.snappedY;
                            root.snapGuideLines = snap.guides;
                            snapCanvas.requestPaint();
                        }

                        onReleased: {
                            root._tilePressed = false;
                            if (root.isDragging && root.draggingName === tile.modelData.name) {
                                const finalX = root.dragPreviewX;
                                const finalY = root.dragPreviewY;
                                root.isDragging = false;
                                root.draggingName = "";
                                root.snapGuideLines = [];
                                snapCanvas.requestPaint();
                                if (finalX !== startLogicalX || finalY !== startLogicalY) {
                                    root.monitorMoved(tile.modelData.name, finalX, finalY);
                                }
                            }
                        }

                        onCanceled: {
                            root._tilePressed = false;
                            if (root.isDragging && root.draggingName === tile.modelData.name) {
                                root.isDragging = false;
                                root.draggingName = "";
                                root.snapGuideLines = [];
                                snapCanvas.requestPaint();
                            }
                        }
                    }
                }
            }
        }

        // Subtle drag hint top-right
        StyledText {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 12 * Appearance.effectiveScale
            visible: !root.isDragging && root.activeMonitors.length > 1
            text: I18nService.tr("Drag screens to arrange · Snap enabled")
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colSubtext
            opacity: 0.75
        }

        // Live floating coordinate pill during drag
        Rectangle {
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 10 * Appearance.effectiveScale
            visible: root.isDragging
            z: 60
            implicitWidth: dragHudRow.implicitWidth + 24 * Appearance.effectiveScale
            implicitHeight: 28 * Appearance.effectiveScale
            radius: 14 * Appearance.effectiveScale
            color: Appearance.m3colors.m3inverseSurface

            RowLayout {
                id: dragHudRow
                anchors.centerIn: parent
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: `${root.draggingName} · ${root.dragPreviewX} × ${root.dragPreviewY}`
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.family: Appearance.font.family.numbers
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3inverseOnSurface
                }

                Rectangle {
                    visible: root.dragSnappedX || root.dragSnappedY
                    implicitWidth: snapLabel.implicitWidth + 10 * Appearance.effectiveScale
                    implicitHeight: 18 * Appearance.effectiveScale
                    radius: 9 * Appearance.effectiveScale
                    color: Appearance.colors.colPrimary

                    StyledText {
                        id: snapLabel
                        anchors.centerIn: parent
                        text: I18nService.tr("Snapped")
                        font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }

        // Overlap / Gap Detection Banner
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottomMargin: 10 * Appearance.effectiveScale
            visible: !root.isDragging && (root.layoutIssues.hasOverlap || root.layoutIssues.hasGaps)
            z: 60
            implicitWidth: Math.min(parent.width - 24 * Appearance.effectiveScale, warnRow.implicitWidth + 20 * Appearance.effectiveScale)
            implicitHeight: 34 * Appearance.effectiveScale
            radius: 17 * Appearance.effectiveScale
            color: Appearance.colors.colWarningContainer

            RowLayout {
                id: warnRow
                anchors.centerIn: parent
                spacing: 8 * Appearance.effectiveScale

                MaterialSymbol {
                    text: "warning"
                    iconSize: 16 * Appearance.effectiveScale
                    color: Appearance.colors.colOnWarningContainer
                }
                StyledText {
                    text: root.layoutIssues.message
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnWarningContainer
                    elide: Text.ElideRight
                    Layout.maximumWidth: canvasCard.width - 170 * Appearance.effectiveScale
                }
                RippleButton {
                    implicitHeight: 24 * Appearance.effectiveScale
                    implicitWidth: snapBtnText.implicitWidth + 18 * Appearance.effectiveScale
                    buttonRadius: 12 * Appearance.effectiveScale
                    colBackground: Appearance.colors.colWarning
                    onClicked: root.quickArrangeRequested("auto")
                    contentItem: StyledText {
                        id: snapBtnText
                        text: I18nService.tr("Snap Together")
                        font.pixelSize: Math.round(10 * Appearance.effectiveScale)
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnWarning
                    }
                }
            }
        }
    }

    // ── Disabled Monitors Tray ──
    Flow {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale
        visible: root.disabledMonitors.length > 0

        StyledText {
            text: I18nService.tr("Disabled:")
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
            height: 34 * Appearance.effectiveScale
            verticalAlignment: Text.AlignVCenter
        }

        Repeater {
            model: root.disabledMonitors
            delegate: SegmentedButton {
                required property var modelData
                isHighlighted: root.selectedMonitorName === modelData.name
                iconName: "visibility_off"
                iconSize: 16 * Appearance.effectiveScale
                buttonText: `${modelData.name} · ${I18nService.tr("Disabled")}`
                colInactive: Appearance.m3colors.m3surfaceContainerHigh
                leftPadding: 12 * Appearance.effectiveScale
                rightPadding: 12 * Appearance.effectiveScale
                implicitHeight: 34 * Appearance.effectiveScale
                onClicked: root.monitorSelected(modelData.name)
            }
        }
    }

    // ── Quick Multi-Monitor Mode Bar ──
    Flow {
        Layout.fillWidth: true
        spacing: 6 * Appearance.effectiveScale
        visible: (root.monitors || []).length > 1

        SegmentedButton {
            iconName: "splitscreen"
            iconSize: 16 * Appearance.effectiveScale
            buttonText: I18nService.tr("Extend")
            colInactive: Appearance.m3colors.m3surfaceContainerHigh
            leftPadding: 12 * Appearance.effectiveScale
            rightPadding: 12 * Appearance.effectiveScale
            implicitHeight: 36 * Appearance.effectiveScale
            onClicked: root.quickDisplayModeRequested("extend")
        }

        SegmentedButton {
            iconName: "flip"
            iconSize: 16 * Appearance.effectiveScale
            buttonText: I18nService.tr("Mirror")
            colInactive: Appearance.m3colors.m3surfaceContainerHigh
            leftPadding: 12 * Appearance.effectiveScale
            rightPadding: 12 * Appearance.effectiveScale
            implicitHeight: 36 * Appearance.effectiveScale
            onClicked: root.quickDisplayModeRequested("mirror")
        }

        SegmentedButton {
            iconName: "monitor"
            iconSize: 16 * Appearance.effectiveScale
            buttonText: I18nService.tr("External Only")
            colInactive: Appearance.m3colors.m3surfaceContainerHigh
            leftPadding: 12 * Appearance.effectiveScale
            rightPadding: 12 * Appearance.effectiveScale
            implicitHeight: 36 * Appearance.effectiveScale
            visible: root.hasExternalMonitor() && root.hasInternalMonitor()
            onClicked: root.quickDisplayModeRequested("external")
        }

        SegmentedButton {
            iconName: "laptop_mac"
            iconSize: 16 * Appearance.effectiveScale
            buttonText: I18nService.tr("Laptop Only")
            colInactive: Appearance.m3colors.m3surfaceContainerHigh
            leftPadding: 12 * Appearance.effectiveScale
            rightPadding: 12 * Appearance.effectiveScale
            implicitHeight: 36 * Appearance.effectiveScale
            visible: root.hasExternalMonitor() && root.hasInternalMonitor()
            onClicked: root.quickDisplayModeRequested("internal")
        }
    }
}
