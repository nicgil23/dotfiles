import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

/**
 * Multi-screen Identify overlay.
 * Renders a crisp Material 3 floating identification card simultaneously
 * on every connected screen so the user can tell outputs apart immediately.
 */
Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: overlayWin
        required property var modelData
        screen: modelData

        visible: DisplayService.identifying
        color: "transparent"

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nandoroid:display-identify"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        readonly property int monitorIdx: {
            const list = DisplayService.allMonitors || [];
            for (let i = 0; i < list.length; i++) {
                if (list[i].name === modelData.name) return i;
            }
            return -1;
        }

        readonly property var monitorData: {
            if (monitorIdx < 0) return null;
            return DisplayService.allMonitors[monitorIdx];
        }

        readonly property string transformLabel: {
            const t = monitorData ? (parseInt(monitorData.transform) || 0) : 0;
            if (t === 1) return "90°";
            if (t === 2) return "180°";
            if (t === 3) return "270°";
            return "";
        }

        // Click anywhere to dismiss early
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: DisplayService.stopIdentify()
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(overlayWin.width - 48 * Appearance.effectiveScale, Math.max(300 * Appearance.effectiveScale, contentCol.implicitWidth + 64 * Appearance.effectiveScale))
            height: contentCol.implicitHeight + 56 * Appearance.effectiveScale
            radius: 32 * Appearance.effectiveScale
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: Math.max(2, 2 * Appearance.effectiveScale)
            border.color: Appearance.colors.colPrimary

            StyledRectangularShadow {
                target: card
                radius: card.radius
                color: Qt.rgba(0, 0, 0, 0.45)
                z: -1
            }

            ColumnLayout {
                id: contentCol
                anchors.centerIn: parent
                width: Math.min(parent.width - 48 * Appearance.effectiveScale, 420 * Appearance.effectiveScale)
                spacing: 12 * Appearance.effectiveScale

                // Number badge
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    width: 68 * Appearance.effectiveScale
                    height: 68 * Appearance.effectiveScale
                    radius: 34 * Appearance.effectiveScale
                    color: Appearance.colors.colPrimary

                    StyledText {
                        anchors.centerIn: parent
                        text: overlayWin.monitorIdx >= 0 ? String(overlayWin.monitorIdx + 1) : "?"
                        font.pixelSize: Math.round(32 * Appearance.effectiveScale)
                        font.family: Appearance.font.family.title
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnPrimary
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: overlayWin.modelData.name
                    font.pixelSize: Math.round(28 * Appearance.effectiveScale)
                    font.family: Appearance.font.family.title
                    font.weight: Font.DemiBold
                    color: Appearance.m3colors.m3onSurface
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: overlayWin.monitorData ? (overlayWin.monitorData.friendlyName || overlayWin.monitorData.description || "") : ""
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                    visible: text !== ""
                }

                // Specs pill
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: specsRow.implicitWidth + 28 * Appearance.effectiveScale
                    implicitHeight: 34 * Appearance.effectiveScale
                    radius: 17 * Appearance.effectiveScale
                    color: Appearance.m3colors.m3surfaceContainerLow

                    RowLayout {
                        id: specsRow
                        anchors.centerIn: parent
                        spacing: 8 * Appearance.effectiveScale

                        StyledText {
                            text: {
                                const m = overlayWin.monitorData;
                                if (!m) return overlayWin.modelData.width + "×" + overlayWin.modelData.height;
                                const hz = Math.round(Number(m.effectiveRefresh || m.refreshRate || 60));
                                const sc = Math.round((Number(m.scale) || 1.0) * 100);
                                return `${m.effectiveWidth || m.width}×${m.effectiveHeight || m.height} @ ${hz}Hz · ${sc}% · (${m.x}, ${m.y})`;
                            }
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.family: Appearance.font.family.numbers
                            font.weight: Font.Medium
                            color: Appearance.m3colors.m3onSurface
                        }

                        Rectangle {
                            visible: overlayWin.transformLabel !== ""
                            implicitWidth: rotText.implicitWidth + 12 * Appearance.effectiveScale
                            implicitHeight: 20 * Appearance.effectiveScale
                            radius: 10 * Appearance.effectiveScale
                            color: Appearance.colors.colPrimaryContainer

                            StyledText {
                                id: rotText
                                anchors.centerIn: parent
                                text: overlayWin.transformLabel
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: I18nService.tr("Click anywhere to dismiss")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    opacity: 0.75
                }
            }
        }
    }
}
