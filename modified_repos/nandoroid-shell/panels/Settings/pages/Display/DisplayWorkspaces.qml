import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

/**
 * Permanent Workspace Assignment section for Hyprland monitors.
 * Writes `workspace = N, monitor:X, default:true, persistent:true` rules
 * atomically via DisplayService into `~/.config/hypr/nandoroid/displays.conf`.
 */
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 2 * Appearance.effectiveScale

    property var monitors: []
    property var stagedMonitors: ({})
    property var stagedWorkspaces: ({})
    property string selectedMonitorName: ""

    signal monitorSelected(string name)
    signal workspaceToggleRequested(int wsId, string monitorName)
    signal workspaceDefaultRequested(int wsId, string monitorName)
    signal monitorPersistentToggled(string monitorName, bool persistent)
    signal workspaceTemplateRequested(string templateName)

    SearchHandler {
        searchString: "Workspace Assignment"
        aliases: ["Workspaces", "Pin Workspaces", "Monitor Workspaces", "Persistent Workspaces", "Default Workspace"]
    }

    function boundIdsForMonitor(monName) {
        const out = [];
        const rules = root.stagedWorkspaces || {};
        for (let ws = 1; ws <= 10; ws++) {
            const r = rules[String(ws)];
            if (r && r.monitor === monName) out.push(ws);
        }
        return out;
    }

    function defaultIdForMonitor(monName) {
        const rules = root.stagedWorkspaces || {};
        for (let ws = 1; ws <= 10; ws++) {
            const r = rules[String(ws)];
            if (r && r.monitor === monName && r.isDefault) return ws;
        }
        return -1;
    }

    function allPersistentForMonitor(monName) {
        const ids = boundIdsForMonitor(monName);
        if (ids.length === 0) return false;
        const rules = root.stagedWorkspaces || {};
        return ids.every(id => !!(rules[String(id)] && rules[String(id)].persistent));
    }

    readonly property var selectedBoundIds: root.selectedMonitorName !== "" ? boundIdsForMonitor(root.selectedMonitorName) : []
    readonly property int selectedDefaultId: root.selectedMonitorName !== "" ? defaultIdForMonitor(root.selectedMonitorName) : -1
    readonly property bool selectedPersistent: root.selectedMonitorName !== "" ? allPersistentForMonitor(root.selectedMonitorName) : false
    readonly property bool hasMultipleMonitors: (root.monitors || []).length > 1

    // ── Header ──
    RowLayout {
        Layout.fillWidth: true
        Layout.bottomMargin: 8 * Appearance.effectiveScale
        spacing: 10 * Appearance.effectiveScale

        MaterialSymbol {
            text: "workspaces"
            iconSize: 22 * Appearance.effectiveScale
            color: Appearance.colors.colPrimary
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1 * Appearance.effectiveScale
            StyledText {
                text: I18nService.tr("Workspace Assignment")
                font.pixelSize: Appearance.font.pixelSize.large
                font.family: Appearance.font.family.title
                font.weight: Font.Medium
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: I18nService.tr("Permanently pin workspaces 1–10 to monitors in displays.conf")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }
    }

    // ── Monitor Switcher + Workspace 1-10 Grid ──
    SegmentedWrapper {
        Layout.fillWidth: true
        implicitHeight: wsMainCol.implicitHeight + 32 * Appearance.effectiveScale
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: wsMainCol
            anchors.fill: parent
            anchors.margins: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            // Monitor selector pills
            Flow {
                Layout.fillWidth: true
                spacing: 6 * Appearance.effectiveScale

                Repeater {
                    model: root.monitors || []
                    delegate: SegmentedButton {
                        required property var modelData
                        readonly property int count: root.boundIdsForMonitor(modelData.name).length
                        iconName: modelData.isInternal ? "laptop_mac" : "monitor"
                        iconSize: 16 * Appearance.effectiveScale
                        buttonText: `${modelData.name} (${count})`
                        isHighlighted: root.selectedMonitorName === modelData.name
                        implicitHeight: 36 * Appearance.effectiveScale
                        leftPadding: 12 * Appearance.effectiveScale
                        rightPadding: 12 * Appearance.effectiveScale
                        colActive: Appearance.m3colors.m3primary
                        colInactive: Appearance.m3colors.m3surfaceContainerLow
                        onClicked: root.monitorSelected(modelData.name)
                    }
                }
            }

            // Workspaces 1–10 tactile grid
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    Layout.fillWidth: true
                    text: I18nService.tr("Left-click to assign/unassign · Right-click to set as default workspace")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.WordWrap
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 8 * Appearance.effectiveScale

                    Repeater {
                        model: 10
                        delegate: Rectangle {
                            id: wsChip
                            required property int index
                            readonly property int wsId: index + 1
                            readonly property var rule: root.stagedWorkspaces ? root.stagedWorkspaces[String(wsId)] : null
                            readonly property string owner: (rule && rule.monitor) ? rule.monitor : ""
                            readonly property bool ownedBySelected: owner !== "" && owner === root.selectedMonitorName
                            readonly property bool ownedByOther: owner !== "" && owner !== root.selectedMonitorName
                            readonly property bool isDefault: !!(rule && rule.isDefault)
                            readonly property bool isPersistent: !!(rule && rule.persistent)

                            width: Math.max(54 * Appearance.effectiveScale, Math.min(72 * Appearance.effectiveScale, Math.floor((wsMainCol.width - 9 * 8 * Appearance.effectiveScale) / 5)))
                            height: 54 * Appearance.effectiveScale
                            radius: 14 * Appearance.effectiveScale
                            color: ownedBySelected
                                ? Appearance.colors.colPrimary
                                : (ownedByOther ? Appearance.colors.colSecondaryContainer : Appearance.m3colors.m3surfaceContainerLow)
                            border.width: Math.max(1, (isDefault ? 2.5 : (ownedBySelected ? 0 : 1)) * Appearance.effectiveScale)
                            border.color: isDefault
                                ? Appearance.colors.colTertiary
                                : (ownedByOther ? Appearance.colors.colOutlineVariant : Appearance.m3colors.m3outlineVariant)

                            Behavior on color { ColorAnimation { duration: 150 } }

                            // Default star badge
                            MaterialSymbol {
                                visible: wsChip.isDefault
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 4 * Appearance.effectiveScale
                                text: "star"
                                fill: 1
                                iconSize: 12 * Appearance.effectiveScale
                                color: wsChip.ownedBySelected ? Appearance.colors.colOnPrimary : Appearance.colors.colPrimary
                            }

                            // Persistent pin dot
                            Rectangle {
                                visible: wsChip.isPersistent && !wsChip.isDefault
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.margins: 6 * Appearance.effectiveScale
                                width: 6 * Appearance.effectiveScale
                                height: 6 * Appearance.effectiveScale
                                radius: 3 * Appearance.effectiveScale
                                color: wsChip.ownedBySelected
                                    ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.75)
                                    : Appearance.colors.colPrimary
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - 8 * Appearance.effectiveScale
                                spacing: 1

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: String(wsChip.wsId)
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.family: Appearance.font.family.numbers
                                    font.weight: Font.DemiBold
                                    color: wsChip.ownedBySelected
                                        ? Appearance.colors.colOnPrimary
                                        : (wsChip.ownedByOther ? Appearance.colors.colOnSecondaryContainer : Appearance.m3colors.m3onSurface)
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: wsChip.owner !== "" ? wsChip.owner : "—"
                                    font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                                    color: wsChip.ownedBySelected
                                        ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnPrimary, 0.85)
                                        : (wsChip.ownedByOther ? Functions.ColorUtils.applyAlpha(Appearance.colors.colOnSecondaryContainer, 0.8) : Appearance.colors.colSubtext)
                                    elide: Text.ElideMiddle
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    if (!root.selectedMonitorName) return;
                                    if (mouse.button === Qt.RightButton) {
                                        root.workspaceDefaultRequested(wsChip.wsId, root.selectedMonitorName);
                                    } else {
                                        root.workspaceToggleRequested(wsChip.wsId, root.selectedMonitorName);
                                    }
                                }
                            }

                            StyledToolTip {
                                text: {
                                    if (wsChip.owner === "") return `Workspace ${wsChip.wsId}: Unassigned`;
                                    let s = `Workspace ${wsChip.wsId} → ${wsChip.owner}`;
                                    if (wsChip.isDefault) s += " (Default)";
                                    if (wsChip.isPersistent) s += " · Persistent";
                                    return s;
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Default Workspace Picker for Selected Monitor ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.selectedBoundIds.length > 0
        implicitHeight: Math.max(58 * Appearance.effectiveScale, defFlow.implicitHeight + 20 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "star"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            Flow {
                id: defFlow
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Default on ") + root.selectedMonitorName
                    color: Appearance.colors.colOnLayer1
                    height: 32 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                    width: Math.max(120 * Appearance.effectiveScale, parent.width - defPills.implicitWidth - 16 * Appearance.effectiveScale)
                }

                Flow {
                    id: defPills
                    spacing: 3 * Appearance.effectiveScale
                    Repeater {
                        model: root.selectedBoundIds
                        delegate: SegmentedButton {
                            required property int modelData
                            buttonText: String(modelData)
                            isHighlighted: root.selectedDefaultId === modelData
                            implicitHeight: 32 * Appearance.effectiveScale
                            leftPadding: 11 * Appearance.effectiveScale
                            rightPadding: 11 * Appearance.effectiveScale
                            colActive: Appearance.m3colors.m3primary
                            colInactive: Appearance.m3colors.m3surfaceContainerLow
                            onClicked: root.workspaceDefaultRequested(modelData, root.selectedMonitorName)
                        }
                    }
                }
            }
        }
    }

    // ── Persistent Toggle ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: root.selectedBoundIds.length > 0
        implicitHeight: Math.max(60 * Appearance.effectiveScale, persRow.implicitHeight + 16 * Appearance.effectiveScale)
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        RowLayout {
            id: persRow
            anchors.fill: parent
            anchors.leftMargin: 16 * Appearance.effectiveScale
            anchors.rightMargin: 16 * Appearance.effectiveScale
            spacing: 14 * Appearance.effectiveScale

            MaterialSymbol {
                text: "push_pin"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * Appearance.effectiveScale
                StyledText {
                    text: I18nService.tr("Keep Workspaces Persistent")
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    text: I18nService.tr("Keep assigned workspaces on ") + root.selectedMonitorName + I18nService.tr(" alive even when empty")
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }
            AndroidToggle {
                checked: root.selectedPersistent
                onToggled: root.monitorPersistentToggled(root.selectedMonitorName, !root.selectedPersistent)
            }
        }
    }

    // ── Quick Templates + Summary ──
    SegmentedWrapper {
        Layout.fillWidth: true
        implicitHeight: tmplCol.implicitHeight + 24 * Appearance.effectiveScale
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: tmplCol
            anchors.fill: parent
            anchors.margins: 14 * Appearance.effectiveScale
            spacing: 10 * Appearance.effectiveScale

            Flow {
                Layout.fillWidth: true
                spacing: 6 * Appearance.effectiveScale

                SegmentedButton {
                    iconName: "view_column"
                    iconSize: 16 * Appearance.effectiveScale
                    buttonText: I18nService.tr("Split Evenly")
                    implicitHeight: 34 * Appearance.effectiveScale
                    leftPadding: 12 * Appearance.effectiveScale
                    rightPadding: 12 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerLow
                    visible: root.hasMultipleMonitors
                    onClicked: root.workspaceTemplateRequested("split")
                }

                SegmentedButton {
                    iconName: "filter_center_focus"
                    iconSize: 16 * Appearance.effectiveScale
                    buttonText: I18nService.tr("Primary Focus (1–7 / 8–10)")
                    implicitHeight: 34 * Appearance.effectiveScale
                    leftPadding: 12 * Appearance.effectiveScale
                    rightPadding: 12 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerLow
                    visible: root.hasMultipleMonitors
                    onClicked: root.workspaceTemplateRequested("primary_focus")
                }

                SegmentedButton {
                    iconName: "backspace"
                    iconSize: 16 * Appearance.effectiveScale
                    buttonText: I18nService.tr("Clear ") + root.selectedMonitorName
                    implicitHeight: 34 * Appearance.effectiveScale
                    leftPadding: 12 * Appearance.effectiveScale
                    rightPadding: 12 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerLow
                    visible: root.selectedBoundIds.length > 0
                    onClicked: root.workspaceTemplateRequested("clear_selected")
                }

                SegmentedButton {
                    iconName: "clear_all"
                    iconSize: 16 * Appearance.effectiveScale
                    buttonText: I18nService.tr("Clear All")
                    implicitHeight: 34 * Appearance.effectiveScale
                    leftPadding: 12 * Appearance.effectiveScale
                    rightPadding: 12 * Appearance.effectiveScale
                    colInactive: Appearance.m3colors.m3surfaceContainerLow
                    visible: Object.keys(root.stagedWorkspaces || {}).length > 0
                    onClicked: root.workspaceTemplateRequested("clear_all")
                }
            }

            // Summary strip
            Flow {
                Layout.fillWidth: true
                spacing: 8 * Appearance.effectiveScale
                visible: (root.monitors || []).length > 0

                Repeater {
                    model: root.monitors || []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var ids: root.boundIdsForMonitor(modelData.name)
                        readonly property int defId: root.defaultIdForMonitor(modelData.name)
                        implicitWidth: sumRow.implicitWidth + 16 * Appearance.effectiveScale
                        implicitHeight: 26 * Appearance.effectiveScale
                        radius: 13 * Appearance.effectiveScale
                        color: Appearance.m3colors.m3surfaceContainerLow

                        Row {
                            id: sumRow
                            anchors.centerIn: parent
                            spacing: 6 * Appearance.effectiveScale
                            StyledText {
                                text: modelData.name + ":"
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                text: ids.length > 0
                                    ? ids.map(id => id === defId ? `${id}★` : String(id)).join(" ")
                                    : I18nService.tr("Dynamic")
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.family: Appearance.font.family.numbers
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }
}
