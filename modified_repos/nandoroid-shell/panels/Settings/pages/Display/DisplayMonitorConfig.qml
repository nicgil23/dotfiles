import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

/**
 * Per-monitor configuration card group.
 * Covers Enable/Disable, Primary, Resolution, Refresh Rate, Scaling (presets + stepper),
 * Orientation (+ Auto-Rotation toggle for internal touchscreen displays),
 * Position (X/Y + quick relative placement), Mirroring, VRR, 10-bit Color, and Brightness.
 * All rows wrap cleanly for narrow/portrait screens.
 */
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 2 * Appearance.effectiveScale

    property var monitorInfo: null
    property var monitorState: null
    property var allMonitors: []
    property var stagedMonitors: ({})
    property int enabledCount: 1
    property bool isPrimary: false

    signal fieldChanged(string name, string field, var value)
    signal setPrimaryRequested(string name)
    signal relativePositionRequested(string name, string direction)

    SearchHandler {
        searchString: "Monitor Configuration"
        aliases: ["Resolution", "Refresh Rate", "Scaling", "Orientation", "Rotation", "Auto-Rotation", "VRR", "Adaptive Sync", "10-bit", "Bitdepth", "Brightness", "Mirror", "Position", "Disable Monitor"]
    }

    readonly property bool hasMonitor: root.monitorInfo !== null && root.monitorState !== null
    readonly property bool isDisabled: hasMonitor && !!root.monitorState.disabled
    readonly property bool isMirroring: hasMonitor && !!root.monitorState.mirrorOf && root.monitorState.mirrorOf !== "" && root.monitorState.mirrorOf !== "none"
    readonly property bool isOnlyEnabled: hasMonitor && !isDisabled && root.enabledCount <= 1
    readonly property bool isCompact: root.width < 600 * Appearance.effectiveScale

    readonly property string currentResolution: hasMonitor
        ? `${Math.round(root.monitorState.width)}x${Math.round(root.monitorState.height)}`
        : "1920x1080"

    readonly property var availableResolutions: {
        if (!root.monitorInfo) return [];
        const res = root.monitorInfo.resolutionsList || DisplayService.getResolutions(root.monitorInfo);
        if (res.indexOf(root.currentResolution) === -1) return [root.currentResolution].concat(res);
        return res;
    }

    readonly property var availableRates: {
        if (!root.monitorInfo) return [60.0];
        return DisplayService.getRefreshRatesForResolution(root.monitorInfo, root.currentResolution);
    }

    readonly property var mirrorCandidates: {
        if (!hasMonitor) return [];
        const out = [];
        const list = root.allMonitors || [];
        for (let i = 0; i < list.length; i++) {
            const m = list[i];
            if (m.name === root.monitorState.name) continue;
            const st = root.stagedMonitors ? root.stagedMonitors[m.name] : null;
            if (st && st.disabled) continue;
            if (st && st.mirrorOf && st.mirrorOf !== "" && st.mirrorOf !== "none") continue;
            out.push(m.name);
        }
        return out;
    }

    readonly property var brightnessMon: hasMonitor ? Brightness.getMonitorByName(root.monitorState.name) : null

    // ── Section Header ──
    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 8 * Appearance.effectiveScale
        spacing: 10 * Appearance.effectiveScale

        MaterialSymbol {
            text: "settings_input_component"
            iconSize: 22 * Appearance.effectiveScale
            color: Appearance.colors.colPrimary
        }
        StyledText {
            Layout.fillWidth: true
            text: {
                if (!root.hasMonitor) return I18nService.tr("Monitor Configuration");
                const friendly = root.monitorInfo.friendlyName || root.monitorInfo.description || "";
                return friendly !== "" ? `${root.monitorState.name} — ${friendly}` : root.monitorState.name;
            }
            font.pixelSize: Appearance.font.pixelSize.large
            font.family: Appearance.font.family.title
            font.weight: Font.Medium
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }

        // Logical size chip
        Rectangle {
            visible: root.hasMonitor && !root.isDisabled && !root.isMirroring
            implicitWidth: logChipText.implicitWidth + 16 * Appearance.effectiveScale
            implicitHeight: 24 * Appearance.effectiveScale
            radius: 12 * Appearance.effectiveScale
            color: Appearance.m3colors.m3surfaceContainerHigh

            StyledText {
                id: logChipText
                anchors.centerIn: parent
                text: {
                    if (!root.hasMonitor) return "";
                    const sz = DisplayService.logicalSize(root.monitorState.width, root.monitorState.height, root.monitorState.scale, root.monitorState.transform);
                    return `${sz.width}×${sz.height} logical`;
                }
                font.pixelSize: Appearance.font.pixelSize.smallest
                font.family: Appearance.font.family.numbers
                color: Appearance.colors.colSubtext
            }
        }
    }

    // ── Enable / Disable Display ──
    SegmentedWrapper {
        Layout.fillWidth: true
        implicitHeight: Math.max(60 * Appearance.effectiveScale, enableRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: enableRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: root.isDisabled ? "visibility_off" : "visibility"
                iconSize: 22 * Appearance.effectiveScale
                color: root.isDisabled ? Appearance.colors.colSubtext : Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                StyledText {
                    text: I18nService.tr("Enable Display")
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.isOnlyEnabled
                        ? I18nService.tr("At least one display must remain enabled")
                        : (root.isDisabled ? I18nService.tr("Output is disabled — toggle on to restore") : I18nService.tr("Output is active"))
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }
            AndroidToggle {
                checked: !root.isDisabled
                enabled: !root.isOnlyEnabled
                opacity: enabled ? 1.0 : 0.45
                onToggled: {
                    if (!root.hasMonitor || root.isOnlyEnabled) return;
                    root.fieldChanged(root.monitorState.name, "disabled", !root.isDisabled);
                }
            }
        }
    }

    // ── Primary Display ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring && (root.allMonitors || []).length > 1
        implicitHeight: Math.max(60 * Appearance.effectiveScale, primaryRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: primaryRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "star"
                fill: root.isPrimary ? 1 : 0
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                StyledText {
                    text: I18nService.tr("Primary Display")
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (!root.hasMonitor) return "";
                        const atOrigin = Math.round(root.monitorState.x || 0) === 0 && Math.round(root.monitorState.y || 0) === 0;
                        if (root.isPrimary && atOrigin) return I18nService.tr("Anchored at origin (0, 0)");
                        if (root.isPrimary) return I18nService.tr(`Currently at (${Math.round(root.monitorState.x || 0)}, ${Math.round(root.monitorState.y || 0)})`);
                        return I18nService.tr("Re-anchors layout origin to this screen");
                    }
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }

            RippleButton {
                implicitHeight: 34 * Appearance.effectiveScale
                implicitWidth: primBtnText.implicitWidth + 24 * Appearance.effectiveScale
                buttonRadius: 17 * Appearance.effectiveScale
                enabled: !root.isPrimary
                colBackground: root.isPrimary ? Appearance.m3colors.m3surfaceContainerLow : Appearance.colors.colPrimary
                colText: root.isPrimary ? Appearance.colors.colSubtext : Appearance.colors.colOnPrimary
                onClicked: if (root.hasMonitor) root.setPrimaryRequested(root.monitorState.name)

                contentItem: StyledText {
                    id: primBtnText
                    text: root.isPrimary ? I18nService.tr("Primary") : I18nService.tr("Set Primary")
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: parent.colText
                }
            }
        }
    }

    // ── Resolution ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled
        implicitHeight: Math.max(60 * Appearance.effectiveScale, resFlow.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "aspect_ratio"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            Flow {
                id: resFlow
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Resolution")
                    color: Appearance.colors.colOnLayer1
                    height: 40 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                    width: Math.max(120 * Appearance.effectiveScale, root.isCompact ? parent.width : parent.width - 210 * Appearance.effectiveScale)
                }

                StyledComboBox {
                    width: Math.min(196 * Appearance.effectiveScale, resFlow.width)
                    implicitHeight: 40 * Appearance.effectiveScale
                    bgRadius: height / 2
                    searchable: false
                    text: root.currentResolution
                    model: root.availableResolutions
                    onAccepted: (val) => {
                        if (!root.hasMonitor) return;
                        const parts = val.split("x");
                        if (parts.length !== 2) return;
                        const w = parseInt(parts[0]);
                        const h = parseInt(parts[1]);
                        if (isNaN(w) || isNaN(h)) return;
                        const bestHz = DisplayService.closestRefreshRate(root.monitorInfo, val, root.monitorState.refreshRate || 60);
                        root.fieldChanged(root.monitorState.name, "width", w);
                        root.fieldChanged(root.monitorState.name, "height", h);
                        root.fieldChanged(root.monitorState.name, "refreshRate", Number(bestHz.toFixed(2)));
                    }
                }
            }
        }
    }

    // ── Refresh Rate ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled
        implicitHeight: Math.max(60 * Appearance.effectiveScale, hzFlow.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "speed"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            Flow {
                id: hzFlow
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Refresh Rate")
                    color: Appearance.colors.colOnLayer1
                    height: 38 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                    width: Math.max(120 * Appearance.effectiveScale, root.isCompact ? parent.width : Math.max(120 * Appearance.effectiveScale, parent.width - hzControl.implicitWidth - 16 * Appearance.effectiveScale))
                }

                Item {
                    id: hzControl
                    implicitWidth: root.availableRates.length <= 4 ? hzPills.implicitWidth : hzCombo.implicitWidth
                    implicitHeight: 38 * Appearance.effectiveScale
                    width: Math.min(implicitWidth, hzFlow.width)

                    Row {
                        id: hzPills
                        visible: root.availableRates.length <= 4
                        spacing: 3 * Appearance.effectiveScale
                        Repeater {
                            model: root.availableRates
                            delegate: SegmentedButton {
                                required property real modelData
                                buttonText: (Math.abs(modelData - Math.round(modelData)) < 0.05
                                    ? Math.round(modelData).toString()
                                    : modelData.toFixed(2)) + " Hz"
                                isHighlighted: root.hasMonitor && Math.abs((root.monitorState.refreshRate || 60) - modelData) < 0.02
                                implicitHeight: 36 * Appearance.effectiveScale
                                leftPadding: 12 * Appearance.effectiveScale
                                rightPadding: 12 * Appearance.effectiveScale
                                colActive: Appearance.m3colors.m3primary
                                colInactive: Appearance.m3colors.m3surfaceContainerLow
                                onClicked: root.fieldChanged(root.monitorState.name, "refreshRate", Number(modelData.toFixed(2)))
                            }
                        }
                    }

                    StyledComboBox {
                        id: hzCombo
                        visible: root.availableRates.length > 4
                        width: Math.min(160 * Appearance.effectiveScale, hzFlow.width)
                        implicitHeight: 38 * Appearance.effectiveScale
                        bgRadius: height / 2
                        searchable: false
                        text: root.hasMonitor ? `${Number(root.monitorState.refreshRate || 60).toFixed(2)} Hz` : "60.00 Hz"
                        model: root.availableRates.map(r => `${Number(r).toFixed(2)} Hz`)
                        onAccepted: (val) => {
                            const hz = parseFloat(val);
                            if (!isNaN(hz)) root.fieldChanged(root.monitorState.name, "refreshRate", Number(hz.toFixed(2)));
                        }
                    }
                }
            }
        }
    }

    // ── Display Scaling (Presets + Fine Stepper) ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring
        implicitHeight: Math.max(64 * Appearance.effectiveScale, scaleCol.implicitHeight + 24 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "zoom_out_map"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 18 * Appearance.effectiveScale
            }

            ColumnLayout {
                id: scaleCol
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: I18nService.tr("Display Scaling")
                        color: Appearance.colors.colOnLayer1
                        Layout.fillWidth: true
                    }
                    StyledStepper {
                        from: 0.5
                        to: 3.0
                        stepSize: 0.05
                        displayFactor: 100
                        decimals: 0
                        suffix: "%"
                        value: root.hasMonitor ? (root.monitorState.scale || 1.0) : 1.0
                        onValueChanged: {
                            if (!root.hasMonitor) return;
                            const rounded = Number(value.toFixed(2));
                            if (Math.abs(rounded - (root.monitorState.scale || 1.0)) > 0.005) {
                                root.fieldChanged(root.monitorState.name, "scale", rounded);
                            }
                        }
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 4 * Appearance.effectiveScale

                    Repeater {
                        model: [1.0, 1.2, 1.25, 1.5, 1.75, 2.0]
                        delegate: SegmentedButton {
                            required property real modelData
                            buttonText: Math.round(modelData * 100) + "%"
                            isHighlighted: root.hasMonitor && Math.abs((root.monitorState.scale || 1.0) - modelData) < 0.015
                            implicitHeight: 32 * Appearance.effectiveScale
                            leftPadding: 11 * Appearance.effectiveScale
                            rightPadding: 11 * Appearance.effectiveScale
                            colActive: Appearance.m3colors.m3primary
                            colInactive: Appearance.m3colors.m3surfaceContainerLow
                            onClicked: root.fieldChanged(root.monitorState.name, "scale", modelData)
                        }
                    }
                }
            }
        }
    }

    // ── Orientation ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring
        implicitHeight: Math.max(60 * Appearance.effectiveScale, orientFlow.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "screen_rotation"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            Flow {
                id: orientFlow
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Orientation")
                    color: Appearance.colors.colOnLayer1
                    height: 36 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                    width: Math.max(100 * Appearance.effectiveScale, root.isCompact ? parent.width : Math.max(100 * Appearance.effectiveScale, parent.width - orientBtns.implicitWidth - 16 * Appearance.effectiveScale))
                }

                Flow {
                    id: orientBtns
                    spacing: 3 * Appearance.effectiveScale
                    Repeater {
                        model: [
                            { label: I18nService.tr("Normal"), value: 0 },
                            { label: "90°", value: 1 },
                            { label: "180°", value: 2 },
                            { label: "270°", value: 3 }
                        ]
                        delegate: SegmentedButton {
                            required property var modelData
                            buttonText: modelData.label
                            isHighlighted: root.hasMonitor && (parseInt(root.monitorState.transform) || 0) === modelData.value
                            implicitHeight: 36 * Appearance.effectiveScale
                            leftPadding: 12 * Appearance.effectiveScale
                            rightPadding: 12 * Appearance.effectiveScale
                            colActive: Appearance.m3colors.m3primary
                            colInactive: Appearance.m3colors.m3surfaceContainerLow
                            onClicked: root.fieldChanged(root.monitorState.name, "transform", modelData.value)
                        }
                    }
                }
            }
        }
    }

    // ── Auto-Rotation (Internal touchscreen display only) ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !!root.monitorInfo.isInternal && !root.isDisabled
        implicitHeight: Math.max(60 * Appearance.effectiveScale, autoRotRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: autoRotRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "screen_lock_rotation"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                StyledText {
                    text: I18nService.tr("Auto-Rotation (iio-hyprland)")
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: AutoRotation.active
                        ? I18nService.tr("Physical tablet rotation overrides manual orientation while enabled")
                        : I18nService.tr("Locked to manual orientation")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }
            }
            AndroidToggle {
                checked: AutoRotation.active
                onToggled: AutoRotation.toggle()
            }
        }
    }

    // ── Position (X, Y) & Quick Relative Placement ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring && (root.allMonitors || []).length > 1
        implicitHeight: Math.max(64 * Appearance.effectiveScale, posCol.implicitHeight + 24 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "open_with"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 18 * Appearance.effectiveScale
            }

            ColumnLayout {
                id: posCol
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                Flow {
                    Layout.fillWidth: true
                    spacing: 10 * Appearance.effectiveScale

                    StyledText {
                        text: I18nService.tr("Position")
                        color: Appearance.colors.colOnLayer1
                        height: 35 * Appearance.effectiveScale
                        verticalAlignment: Text.AlignVCenter
                        width: root.isCompact ? parent.width : Math.max(80 * Appearance.effectiveScale, parent.width - posSteppers.implicitWidth - 16 * Appearance.effectiveScale)
                    }

                    Flow {
                        id: posSteppers
                        spacing: 8 * Appearance.effectiveScale

                        StyledStepper {
                            prefix: "X: "
                            suffix: "px"
                            from: -10000
                            to: 10000
                            stepSize: 10
                            decimals: 0
                            value: root.hasMonitor ? Math.round(root.monitorState.x || 0) : 0
                            onValueChanged: {
                                if (!root.hasMonitor) return;
                                const v = Math.round(value);
                                if (v !== Math.round(root.monitorState.x || 0)) {
                                    root.fieldChanged(root.monitorState.name, "x", v);
                                }
                            }
                        }

                        StyledStepper {
                            prefix: "Y: "
                            suffix: "px"
                            from: -10000
                            to: 10000
                            stepSize: 10
                            decimals: 0
                            value: root.hasMonitor ? Math.round(root.monitorState.y || 0) : 0
                            onValueChanged: {
                                if (!root.hasMonitor) return;
                                const v = Math.round(value);
                                if (v !== Math.round(root.monitorState.y || 0)) {
                                    root.fieldChanged(root.monitorState.name, "y", v);
                                }
                            }
                        }
                    }
                }

                // Quick relative placement (only meaningful for non-primary monitors)
                Flow {
                    Layout.fillWidth: true
                    spacing: 4 * Appearance.effectiveScale
                    visible: !root.isPrimary

                    Repeater {
                        model: [
                            { dir: "left", label: I18nService.tr("Left"), icon: "arrow_back" },
                            { dir: "right", label: I18nService.tr("Right"), icon: "arrow_forward" },
                            { dir: "above", label: I18nService.tr("Above"), icon: "arrow_upward" },
                            { dir: "below", label: I18nService.tr("Below"), icon: "arrow_downward" }
                        ]
                        delegate: SegmentedButton {
                            required property var modelData
                            iconName: modelData.icon
                            iconSize: 16 * Appearance.effectiveScale
                            buttonText: modelData.label
                            implicitHeight: 32 * Appearance.effectiveScale
                            leftPadding: 10 * Appearance.effectiveScale
                            rightPadding: 10 * Appearance.effectiveScale
                            colInactive: Appearance.m3colors.m3surfaceContainerLow
                            onClicked: if (root.hasMonitor) root.relativePositionRequested(root.monitorState.name, modelData.dir)
                        }
                    }
                }
            }
        }
    }

    // ── Mirror Display ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && (root.mirrorCandidates.length > 0 || root.isMirroring)
        implicitHeight: Math.max(60 * Appearance.effectiveScale, mirrorCol.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "flip"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            ColumnLayout {
                id: mirrorCol
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: I18nService.tr("Mirror Display")
                        color: Appearance.colors.colOnLayer1
                        Layout.fillWidth: true
                    }
                    AndroidToggle {
                        checked: root.isMirroring
                        onToggled: {
                            if (!root.hasMonitor) return;
                            if (root.isMirroring) {
                                root.fieldChanged(root.monitorState.name, "mirrorOf", "");
                            } else if (root.mirrorCandidates.length > 0) {
                                root.fieldChanged(root.monitorState.name, "mirrorOf", root.mirrorCandidates[0]);
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.isMirroring && root.mirrorCandidates.length > 0
                    spacing: 8 * Appearance.effectiveScale

                    StyledText {
                        text: I18nService.tr("Source")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                        Layout.fillWidth: true
                    }
                    StyledComboBox {
                        implicitWidth: 160 * Appearance.effectiveScale
                        implicitHeight: 36 * Appearance.effectiveScale
                        bgRadius: height / 2
                        searchable: false
                        text: root.monitorState ? (root.monitorState.mirrorOf || "") : ""
                        model: root.mirrorCandidates
                        onAccepted: (val) => {
                            if (root.hasMonitor) root.fieldChanged(root.monitorState.name, "mirrorOf", val);
                        }
                    }
                }
            }
        }
    }

    // ── VRR (Adaptive Sync) ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring
        implicitHeight: Math.max(60 * Appearance.effectiveScale, vrrFlow.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "sync"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            Flow {
                id: vrrFlow
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("VRR (Adaptive Sync)")
                    color: Appearance.colors.colOnLayer1
                    height: 36 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                    width: Math.max(120 * Appearance.effectiveScale, root.isCompact ? parent.width : Math.max(120 * Appearance.effectiveScale, parent.width - vrrBtns.implicitWidth - 16 * Appearance.effectiveScale))
                }

                Flow {
                    id: vrrBtns
                    spacing: 3 * Appearance.effectiveScale
                    Repeater {
                        model: [
                            { label: I18nService.tr("Off"), value: 0 },
                            { label: I18nService.tr("On"), value: 1 },
                            { label: I18nService.tr("Fullscreen"), value: 2 }
                        ]
                        delegate: SegmentedButton {
                            required property var modelData
                            buttonText: modelData.label
                            isHighlighted: root.hasMonitor && (parseInt(root.monitorState.vrr) || 0) === modelData.value
                            implicitHeight: 36 * Appearance.effectiveScale
                            leftPadding: 12 * Appearance.effectiveScale
                            rightPadding: 12 * Appearance.effectiveScale
                            colActive: Appearance.m3colors.m3primary
                            colInactive: Appearance.m3colors.m3surfaceContainerLow
                            onClicked: root.fieldChanged(root.monitorState.name, "vrr", modelData.value)
                        }
                    }
                }
            }
        }
    }

    // ── 10-bit Color ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled && !root.isMirroring
        implicitHeight: Math.max(60 * Appearance.effectiveScale, bitRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: bitRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "palette"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                StyledText {
                    text: I18nService.tr("10-bit Color Depth")
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: I18nService.tr("Enables bitdepth,10 if supported by panel and GPU")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }
            AndroidToggle {
                checked: root.hasMonitor && parseInt(root.monitorState.bitdepth) === 10
                onToggled: {
                    if (!root.hasMonitor) return;
                    root.fieldChanged(root.monitorState.name, "bitdepth", parseInt(root.monitorState.bitdepth) === 10 ? 8 : 10);
                }
            }
        }
    }

    // ── Brightness ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.hasMonitor && !root.isDisabled
        implicitHeight: Math.max(60 * Appearance.effectiveScale, brightRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: brightRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "brightness_6"
                iconSize: 22 * Appearance.effectiveScale
                color: root.brightnessMon ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                RowLayout {
                    spacing: 8 * Appearance.effectiveScale
                    StyledText {
                        text: I18nService.tr("Brightness")
                        color: Appearance.colors.colOnLayer1
                    }
                    Rectangle {
                        visible: root.brightnessMon !== null && root.brightnessMon !== undefined
                        implicitWidth: brBadgeText.implicitWidth + 10 * Appearance.effectiveScale
                        implicitHeight: 18 * Appearance.effectiveScale
                        radius: 9 * Appearance.effectiveScale
                        color: Appearance.m3colors.m3surfaceContainerLow
                        StyledText {
                            id: brBadgeText
                            anchors.centerIn: parent
                            text: (root.brightnessMon && root.brightnessMon.isDdc) ? "DDC/CI" : "Backlight"
                            font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
                StyledText {
                    visible: !root.brightnessMon
                    text: I18nService.tr("Not supported on this output")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                }
            }

            StyledStepper {
                visible: root.brightnessMon !== null && root.brightnessMon !== undefined
                from: 0.0
                to: 1.0
                stepSize: 0.05
                displayFactor: 100
                decimals: 0
                suffix: "%"
                value: root.brightnessMon ? root.brightnessMon.brightness : 0.5
                onValueChanged: {
                    if (root.brightnessMon && Math.abs(root.brightnessMon.brightness - value) > 0.005) {
                        root.brightnessMon.setBrightness(value);
                    }
                }
            }
        }
    }
}
