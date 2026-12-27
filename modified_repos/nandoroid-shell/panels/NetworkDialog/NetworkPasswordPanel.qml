pragma ComponentBehavior: Bound

import "../../core"
import "../../core/functions" as Functions
import "../../services"
import "../../widgets"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

/**
 * WiFi credentials prompt — fullscreen overlay supporting Open, OWE,
 * WEP, WPA2/WPA3 Personal (PSK), and WPA2/WPA3 Enterprise (802.1X).
 * Opened from Settings → Network for connecting or editing saved networks.
 */
Scope {
    id: root

    Loader {
        active: GlobalStates.networkPasswordDialogOpen
        sourceComponent: Variants {
            model: Quickshell.screens
            delegate: PanelWindow {
                id: panelWindow
                required property var modelData
                screen: modelData

                readonly property bool isActive: GlobalStates.activeScreen === modelData
                readonly property var target: GlobalStates.networkPasswordTarget
                visible: GlobalStates.networkPasswordDialogOpen && isActive

                anchors {
                    top: true
                    left: true
                    right: true
                    bottom: true
                }

                color: "transparent"
                WlrLayershell.namespace: "nandoroid:networkpassword"
                WlrLayershell.keyboardFocus: (GlobalStates.networkPasswordDialogOpen && isActive) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                WlrLayershell.layer: (GlobalStates.networkPasswordDialogOpen && isActive) ? WlrLayer.Overlay : WlrLayer.Background
                exclusionMode: ExclusionMode.Ignore

                // Local dialog state (per-screen copy)
                property string securityLabel: "WPA2/WPA3 Personal"

                readonly property var securityOptions: [
                    "Open",
                    "Enhanced Open (OWE)",
                    "WPA2/WPA3 Personal",
                    "WPA2/WPA3 Enterprise (802.1X)",
                    "WEP"
                ]

                readonly property string securityType: {
                    switch (securityLabel) {
                        case "Open": return "open";
                        case "Enhanced Open (OWE)": return "owe";
                        case "WPA2/WPA3 Enterprise (802.1X)": return "enterprise";
                        case "WEP": return "wep";
                        default: return "psk";
                    }
                }

                readonly property bool editMode: GlobalStates.networkPasswordEditMode

                function syncFromTarget() {
                    const t = panelWindow.target;
                    const sec = (t && t.securityType) ? t.securityType : "psk";
                    if (sec === "open") securityLabel = "Open";
                    else if (sec === "owe") securityLabel = "Enhanced Open (OWE)";
                    else if (sec === "enterprise") securityLabel = "WPA2/WPA3 Enterprise (802.1X)";
                    else if (sec === "wep") securityLabel = "WEP";
                    else securityLabel = "WPA2/WPA3 Personal";
                    Network.clearError();
                    authForm.reset();
                    Qt.callLater(() => authForm.focusPrimary());
                }

                function closeDialog() {
                    authForm.reset();
                    Network.clearError();
                    GlobalStates.closeNetworkPassword();
                }

                function tryConnect() {
                    const t = panelWindow.target;
                    if (!t || !authForm.canConnect) return;
                    if (panelWindow.editMode && panelWindow.securityType === "psk") {
                        Network.updateConnectionPassword(t.ssid, authForm.currentPassword, !!t.active);
                        panelWindow.closeDialog();
                        return;
                    }
                    authForm.submit();
                    if (panelWindow.editMode) {
                        panelWindow.closeDialog();
                    }
                }

                Component.onCompleted: Qt.callLater(() => panelWindow.syncFromTarget())

                Connections {
                    target: Network
                    function onWifiNetworksChanged() {
                        const t = panelWindow.target;
                        if (!t || panelWindow.editMode || !GlobalStates.networkPasswordDialogOpen) return;
                        if (Network.activeNetwork && Network.activeNetwork.ssid === t.ssid) {
                            panelWindow.closeDialog();
                        }
                    }
                }

                Connections {
                    target: GlobalStates
                    function onNetworkPasswordDialogOpenChanged() {
                        if (GlobalStates.networkPasswordDialogOpen) {
                            Qt.callLater(() => panelWindow.syncFromTarget());
                        }
                    }
                }

                // Close when clicking outside
                MouseArea {
                    anchors.fill: parent
                    onClicked: panelWindow.closeDialog()
                }

                // Esc to close
                Shortcut {
                    sequence: "Escape"
                    onActivated: panelWindow.closeDialog()
                    enabled: panelWindow.visible
                }

                // Scrim (fullscreen)
                Rectangle {
                    anchors.fill: parent
                    color: Functions.ColorUtils.applyAlpha(Appearance.colors.colLayer0, 0.6)
                    opacity: (GlobalStates.networkPasswordDialogOpen && isActive) ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // Dialog content: same metrics as PolkitPanel.
                Rectangle {
                    id: dialog
                    anchors.centerIn: parent
                    width: Math.max(280 * Appearance.effectiveScale, Math.min(parent.width - 48 * Appearance.effectiveScale, 560 * Appearance.effectiveScale))
                    implicitHeight: contentCol.implicitHeight + (48 * Appearance.effectiveScale)
                    radius: 28 * Appearance.effectiveScale
                    color: Appearance.m3colors.m3surfaceContainerHigh

                    StyledRectangularShadow {
                        target: dialog
                        z: -1
                    }

                    MouseArea {
                        anchors.fill: parent
                        // Prevent click-through to the background scrim
                    }

                    ColumnLayout {
                        id: contentCol
                        anchors.fill: parent
                        anchors.margins: 24 * Appearance.effectiveScale
                        spacing: 0

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: panelWindow.editMode ? "edit" : (panelWindow.securityType === "enterprise" ? "verified_user" : "wifi_password")
                            iconSize: 24 * Appearance.effectiveScale
                            color: Appearance.m3colors.m3secondary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 16 * Appearance.effectiveScale
                            horizontalAlignment: Text.AlignHCenter
                            text: panelWindow.target ? panelWindow.target.ssid : ""
                            font.pixelSize: Appearance.font.pixelSize.huge
                            font.family: Appearance.font.family.title
                            font.weight: Font.Normal
                            color: Appearance.colors.colOnLayer1
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 16 * Appearance.effectiveScale
                            horizontalAlignment: Text.AlignHCenter
                            text: panelWindow.editMode
                                ? I18nService.tr("Update the security and credentials saved for this network.")
                                : I18nService.tr("Enter credentials to connect to this network.")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.m3colors.m3onSurfaceVariant
                            wrapMode: Text.Wrap
                        }

                        // Scrollable Auth Form Body
                        Flickable {
                            Layout.fillWidth: true
                            Layout.topMargin: 20 * Appearance.effectiveScale
                            Layout.preferredHeight: Math.min(formCol.implicitHeight, panelWindow.height * 0.58)
                            Layout.maximumHeight: panelWindow.height * 0.58
                            contentHeight: formCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: StyledScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: formCol
                                width: parent.width
                                spacing: 14 * Appearance.effectiveScale

                                // Security Type Selector (when editing or placeholder)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4 * Appearance.effectiveScale
                                    visible: panelWindow.editMode || (panelWindow.target && panelWindow.target.isPlaceholder)

                                    StyledText {
                                        text: I18nService.tr("Security")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }

                                    StyledComboBox {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 46 * Appearance.effectiveScale
                                        searchable: false
                                        text: panelWindow.securityLabel
                                        model: panelWindow.securityOptions
                                        onAccepted: (val) => panelWindow.securityLabel = val
                                    }
                                }

                                // Dynamic Auth Form (Open / OWE / PSK / WEP / Enterprise 802.1X)
                                WifiAuthForm {
                                    id: authForm
                                    Layout.fillWidth: true
                                    compact: false
                                    showAutoconnect: !panelWindow.editMode
                                    showConnectButton: false
                                    ssid: panelWindow.target ? panelWindow.target.ssid : ""
                                    securityType: panelWindow.securityType
                                    onEnterPressed: panelWindow.tryConnect()
                                }
                            }
                        }

                        // Actions
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 24 * Appearance.effectiveScale
                            spacing: 8 * Appearance.effectiveScale

                            RippleButton {
                                implicitHeight: 40 * Appearance.effectiveScale
                                leftPadding: 16 * Appearance.effectiveScale
                                rightPadding: 16 * Appearance.effectiveScale
                                buttonRadius: 20 * Appearance.effectiveScale
                                buttonText: I18nService.tr("Advanced")
                                colBackground: Appearance.colors.colLayer1
                                colBackgroundHover: Appearance.colors.colLayer1Hover
                                colText: Appearance.colors.colOnLayer1
                                onClicked: {
                                    Network.openAdvancedSettings();
                                    panelWindow.closeDialog();
                                }
                            }

                            Item { Layout.fillWidth: true }

                            RippleButton {
                                implicitHeight: 40 * Appearance.effectiveScale
                                buttonRadius: 20 * Appearance.effectiveScale
                                buttonText: I18nService.tr("Cancel")
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colText: Appearance.m3colors.m3primary
                                onClicked: panelWindow.closeDialog()
                            }

                            RippleButton {
                                implicitHeight: 40 * Appearance.effectiveScale
                                buttonRadius: 20 * Appearance.effectiveScale
                                buttonText: panelWindow.editMode ? I18nService.tr("Save") : I18nService.tr("Connect")
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colText: Appearance.m3colors.m3primary
                                enabled: authForm.canConnect && !Network.wifiConnecting
                                onClicked: panelWindow.tryConnect()
                            }
                        }
                    }
                }
            }
        }
    }
}
