import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

/**
 * Dedicated Display Presets section.
 * Completely separate from shell theme/config presets (~/.config/nandoroid/presets):
 * stores monitor layouts + permanent workspace rules in ~/.config/nandoroid/display-presets/
 * with optional hotplug auto-apply.
 */
ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 10 * Appearance.effectiveScale

    property var stagedMonitors: ({})
    property var stagedWorkspaces: ({})

    SearchHandler {
        searchString: "Display Presets"
        aliases: ["Screen Profiles", "Monitor Presets", "Auto Apply", "Hotplug", "Save Layout", "Dock Mode"]
    }

    property string selectedIcon: "desktop_windows"
    readonly property var iconChoices: [
        "desktop_windows", "laptop_mac", "tv", "present_to_all", "videogame_asset", "work"
    ]

    function saveCurrentPreset() {
        const name = presetNameInput.text.trim();
        if (name.length === 0) return;
        const ok = DisplayService.savePreset(name, root.selectedIcon, root.stagedMonitors, root.stagedWorkspaces, false);
        if (ok) {
            presetNameInput.text = "";
            SnackbarService.show(I18nService.tr("Display preset saved: ") + name);
        }
    }

    function formatDate(isoStr) {
        if (!isoStr) return "";
        try {
            const d = new Date(isoStr);
            if (isNaN(d.getTime())) return "";
            const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            return `${months[d.getMonth()]} ${d.getDate()}, ${d.getFullYear()}`;
        } catch (e) {
            return "";
        }
    }

    // ── Header ──
    RowLayout {
        Layout.fillWidth: true
        spacing: 10 * Appearance.effectiveScale

        MaterialSymbol {
            text: "bookmarks"
            iconSize: 22 * Appearance.effectiveScale
            color: Appearance.colors.colPrimary
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1 * Appearance.effectiveScale
            StyledText {
                text: I18nService.tr("Display Presets")
                font.pixelSize: Appearance.font.pixelSize.large
                font.family: Appearance.font.family.title
                font.weight: Font.Medium
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: I18nService.tr("Saved separately from theme presets · Includes monitors & workspace rules")
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
        }
    }

    // ── Save Current Layout Card ──
    SegmentedWrapper {
        Layout.fillWidth: true
        implicitHeight: saveCol.implicitHeight + 28 * Appearance.effectiveScale
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh
        forcePill: true
        maxRadius: 20 * Appearance.effectiveScale

        ColumnLayout {
            id: saveCol
            anchors.fill: parent
            anchors.margins: 14 * Appearance.effectiveScale
            spacing: 10 * Appearance.effectiveScale

            RowLayout {
                Layout.fillWidth: true
                spacing: 10 * Appearance.effectiveScale

                StyledTextInput {
                    id: presetNameInput
                    Layout.fillWidth: true
                    implicitHeight: 42 * Appearance.effectiveScale
                    inputRadius: 21
                    placeholder: I18nService.tr("Preset name (e.g. Home Desk, Portable, Presentation)")
                    onAccepted: root.saveCurrentPreset()
                }

                RippleButton {
                    implicitHeight: 42 * Appearance.effectiveScale
                    implicitWidth: saveBtnRow.implicitWidth + 28 * Appearance.effectiveScale
                    buttonRadius: 21 * Appearance.effectiveScale
                    colBackground: Appearance.colors.colPrimary
                    enabled: presetNameInput.text.trim().length > 0
                    onClicked: root.saveCurrentPreset()

                    contentItem: Row {
                        id: saveBtnRow
                        anchors.centerIn: parent
                        spacing: 6 * Appearance.effectiveScale
                        MaterialSymbol {
                            text: "save"
                            iconSize: 18 * Appearance.effectiveScale
                            color: Appearance.colors.colOnPrimary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        StyledText {
                            text: I18nService.tr("Save")
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnPrimary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            // Icon picker pills
            Flow {
                Layout.fillWidth: true
                spacing: 6 * Appearance.effectiveScale

                StyledText {
                    text: I18nService.tr("Icon:")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    height: 32 * Appearance.effectiveScale
                    verticalAlignment: Text.AlignVCenter
                }

                Repeater {
                    model: root.iconChoices
                    delegate: SegmentedButton {
                        required property string modelData
                        iconName: modelData
                        iconSize: 18 * Appearance.effectiveScale
                        isHighlighted: root.selectedIcon === modelData
                        implicitHeight: 32 * Appearance.effectiveScale
                        leftPadding: 10 * Appearance.effectiveScale
                        rightPadding: 10 * Appearance.effectiveScale
                        colActive: Appearance.m3colors.m3primary
                        colInactive: Appearance.m3colors.m3surfaceContainerLow
                        onClicked: root.selectedIcon = modelData
                    }
                }
            }
        }
    }

    // ── Empty State ──
    SegmentedWrapper {
        Layout.fillWidth: true
        visible: (DisplayService.presets || []).length === 0
        implicitHeight: 76 * Appearance.effectiveScale
        orientation: Qt.Vertical
        color: Appearance.m3colors.m3surfaceContainerHigh
        forcePill: true
        maxRadius: 20 * Appearance.effectiveScale

        RowLayout {
            anchors.centerIn: parent
            spacing: 10 * Appearance.effectiveScale
            MaterialSymbol {
                text: "bookmark_add"
                iconSize: 22 * Appearance.effectiveScale
                color: Appearance.colors.colSubtext
            }
            StyledText {
                text: I18nService.tr("No display presets saved yet")
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }
    }

    // ── Saved Presets Grid (2 cols on wide, 1 col on narrow/portrait) ──
    Flow {
        id: presetGrid
        Layout.fillWidth: true
        spacing: 12 * Appearance.effectiveScale
        visible: (DisplayService.presets || []).length > 0

        readonly property bool singleCol: width < 560 * Appearance.effectiveScale
        readonly property real cardWidth: singleCol ? width : Math.floor((width - spacing) / 2)

        Repeater {
            model: DisplayService.presets || []
            delegate: Rectangle {
                id: card
                required property var modelData

                readonly property var compat: DisplayService.isPresetCompatible(modelData)
                readonly property bool isActivePreset: DisplayService.activePresetSlug === modelData.slug
                readonly property var savedMonitors: {
                    const mObj = modelData.monitors || {};
                    const out = [];
                    for (const name in mObj) {
                        const st = mObj[name];
                        if (!st) continue;
                        const sz = DisplayService.logicalSize(st.width, st.height, st.scale, st.transform);
                        out.push({
                            name: name,
                            x: Math.round(st.x || 0),
                            y: Math.round(st.y || 0),
                            logW: sz.width,
                            logH: sz.height,
                            disabled: !!st.disabled,
                            mirrorOf: st.mirrorOf || ""
                        });
                    }
                    return out;
                }
                readonly property int monitorCount: savedMonitors.length
                readonly property int wsCount: Object.keys(modelData.workspaces || {}).length

                width: presetGrid.cardWidth
                height: cardCol.implicitHeight + 24 * Appearance.effectiveScale
                radius: 20 * Appearance.effectiveScale
                color: Appearance.m3colors.m3surfaceContainerHigh
                border.width: isActivePreset ? Math.max(1.5, 2 * Appearance.effectiveScale) : 0
                border.color: Appearance.colors.colPrimary

                ColumnLayout {
                    id: cardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12 * Appearance.effectiveScale
                    spacing: 10 * Appearance.effectiveScale

                    // Mini Layout Preview
                    Rectangle {
                        id: previewBox
                        Layout.fillWidth: true
                        Layout.preferredHeight: 88 * Appearance.effectiveScale
                        radius: 14 * Appearance.effectiveScale
                        color: Appearance.m3colors.m3surfaceContainerLow
                        clip: true

                        readonly property var enabledList: card.savedMonitors.filter(m => !m.disabled && !m.mirrorOf)
                        readonly property var bounds: {
                            const l = enabledList;
                            if (l.length === 0) return { minX: 0, minY: 0, w: 1920, h: 1080 };
                            let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
                            for (let i = 0; i < l.length; i++) {
                                minX = Math.min(minX, l[i].x);
                                minY = Math.min(minY, l[i].y);
                                maxX = Math.max(maxX, l[i].x + l[i].logW);
                                maxY = Math.max(maxY, l[i].y + l[i].logH);
                            }
                            return { minX, minY, w: Math.max(100, maxX - minX), h: Math.max(100, maxY - minY) };
                        }
                        readonly property real pScale: {
                            const sx = (width - 28 * Appearance.effectiveScale) / bounds.w;
                            const sy = (height - 20 * Appearance.effectiveScale) / bounds.h;
                            return Math.max(0.01, Math.min(0.06 * Appearance.effectiveScale, Math.min(sx, sy)));
                        }
                        readonly property real offX: (width - bounds.w * pScale) / 2 - bounds.minX * pScale
                        readonly property real offY: (height - bounds.h * pScale) / 2 - bounds.minY * pScale

                        Repeater {
                            model: previewBox.enabledList
                            delegate: Rectangle {
                                required property var modelData
                                x: modelData.x * previewBox.pScale + previewBox.offX
                                y: modelData.y * previewBox.pScale + previewBox.offY
                                width: Math.max(20 * Appearance.effectiveScale, modelData.logW * previewBox.pScale)
                                height: Math.max(16 * Appearance.effectiveScale, modelData.logH * previewBox.pScale)
                                radius: 5 * Appearance.effectiveScale
                                color: (modelData.x === 0 && modelData.y === 0)
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSecondaryContainer
                                border.width: 1
                                border.color: (modelData.x === 0 && modelData.y === 0)
                                    ? Appearance.colors.colOnPrimary
                                    : Appearance.colors.colOutlineVariant

                                StyledText {
                                    anchors.centerIn: parent
                                    text: modelData.name.replace("HDMI-A-", "H").replace("DP-", "D").replace("eDP-", "E")
                                    font.pixelSize: Math.round(8 * Appearance.effectiveScale)
                                    font.weight: Font.DemiBold
                                    color: (modelData.x === 0 && modelData.y === 0)
                                        ? Appearance.colors.colOnPrimary
                                        : Appearance.colors.colOnSecondaryContainer
                                }
                            }
                        }

                        // Compatibility badge
                        Rectangle {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 6 * Appearance.effectiveScale
                            implicitWidth: compatText.implicitWidth + 12 * Appearance.effectiveScale
                            implicitHeight: 18 * Appearance.effectiveScale
                            radius: 9 * Appearance.effectiveScale
                            color: card.compat.compatible
                                ? Appearance.m3colors.m3successContainer
                                : Appearance.colors.colWarningContainer

                            StyledText {
                                id: compatText
                                anchors.centerIn: parent
                                text: card.compat.compatible
                                    ? I18nService.tr("Ready")
                                    : (I18nService.tr("Missing ") + card.compat.missing.join(", "))
                                font.pixelSize: Math.round(9 * Appearance.effectiveScale)
                                font.weight: Font.DemiBold
                                color: card.compat.compatible
                                    ? Appearance.m3colors.m3onSuccessContainer
                                    : Appearance.colors.colOnWarningContainer
                            }
                        }
                    }

                    // Title + metadata
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8 * Appearance.effectiveScale

                        Rectangle {
                            width: 34 * Appearance.effectiveScale
                            height: 34 * Appearance.effectiveScale
                            radius: 10 * Appearance.effectiveScale
                            color: Appearance.colors.colPrimaryContainer

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: card.modelData.icon || "desktop_windows"
                                iconSize: 18 * Appearance.effectiveScale
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText {
                                Layout.fillWidth: true
                                text: card.modelData.name
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.family: Appearance.font.family.title
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer1
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: {
                                    const parts = [];
                                    parts.push(`${card.monitorCount} ${card.monitorCount === 1 ? "monitor" : "monitors"}`);
                                    if (card.wsCount > 0) parts.push(`${card.wsCount} ws`);
                                    const dt = root.formatDate(card.modelData.savedAt);
                                    if (dt) parts.push(dt);
                                    return parts.join(" · ");
                                }
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: Appearance.colors.colSubtext
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // Hotplug auto-apply toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8 * Appearance.effectiveScale

                        MaterialSymbol {
                            text: "bolt"
                            iconSize: 16 * Appearance.effectiveScale
                            color: card.modelData.autoApply ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: I18nService.tr("Auto-apply on hotplug")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }
                        AndroidToggle {
                            checked: !!card.modelData.autoApply
                            onToggled: DisplayService.togglePresetAutoApply(card.modelData.slug, !card.modelData.autoApply)
                        }
                    }

                    // Action buttons
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6 * Appearance.effectiveScale

                        RippleButton {
                            implicitHeight: 32 * Appearance.effectiveScale
                            implicitWidth: 32 * Appearance.effectiveScale
                            buttonRadius: 16 * Appearance.effectiveScale
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: DisplayService.deletePreset(card.modelData.slug)
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "delete"
                                iconSize: 18 * Appearance.effectiveScale
                                color: Appearance.colors.colError
                            }
                            StyledToolTip { text: I18nService.tr("Delete preset") }
                        }

                        RippleButton {
                            implicitHeight: 32 * Appearance.effectiveScale
                            implicitWidth: updText.implicitWidth + 20 * Appearance.effectiveScale
                            buttonRadius: 16 * Appearance.effectiveScale
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            onClicked: {
                                DisplayService.savePreset(
                                    card.modelData.name,
                                    card.modelData.icon,
                                    root.stagedMonitors,
                                    root.stagedWorkspaces,
                                    card.modelData.autoApply,
                                    card.modelData.slug
                                );
                                SnackbarService.show(I18nService.tr("Updated display preset: ") + card.modelData.name);
                            }
                            contentItem: StyledText {
                                id: updText
                                text: I18nService.tr("Update")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: Appearance.colors.colSubtext
                            }
                        }

                        Item { Layout.fillWidth: true }

                        RippleButton {
                            implicitHeight: 32 * Appearance.effectiveScale
                            implicitWidth: applyText.implicitWidth + 24 * Appearance.effectiveScale
                            buttonRadius: 16 * Appearance.effectiveScale
                            colBackground: Appearance.colors.colPrimary
                            onClicked: DisplayService.applyPreset(card.modelData.slug, false)
                            contentItem: StyledText {
                                id: applyText
                                text: I18nService.tr("Apply")
                                font.pixelSize: Appearance.font.pixelSize.small
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnPrimary
                            }
                        }
                    }
                }
            }
        }
    }
}
