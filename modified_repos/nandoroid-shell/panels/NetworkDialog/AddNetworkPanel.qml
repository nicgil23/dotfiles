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
 * Add Network Panel.
 * Acts as a modal dialog across the entire screen supporting Open, OWE,
 * WEP, WPA2/WPA3 Personal (PSK), and WPA2/WPA3 Enterprise (802.1X).
 */
Scope {
    id: root

    Connections {
        target: Network
        function onOpenAddNetworkRequested(ssid, securityType) {
            GlobalStates.addNetworkDialogOpen = true;
        }
    }

    Loader {
        active: GlobalStates.addNetworkDialogOpen
        sourceComponent: Variants {
            model: Quickshell.screens
            delegate: PanelWindow {
                id: panelWindow
                required property var modelData
                screen: modelData

                readonly property bool isActive: GlobalStates.activeScreen === modelData
                visible: GlobalStates.addNetworkDialogOpen && isActive

                anchors {
                    top: true
                    left: true
                    right: true
                    bottom: true
                }

                color: "transparent"
                WlrLayershell.namespace: "nandoroid:networkadd"
                WlrLayershell.keyboardFocus: (GlobalStates.addNetworkDialogOpen && isActive) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
                WlrLayershell.layer: (GlobalStates.addNetworkDialogOpen && isActive) ? WlrLayer.Overlay : WlrLayer.Background
                exclusionMode: ExclusionMode.Ignore

                // State
                property bool isHidden: false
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

                function setSecurityFromType(t) {
                    if (t === "open") securityLabel = "Open";
                    else if (t === "owe") securityLabel = "Enhanced Open (OWE)";
                    else if (t === "enterprise") securityLabel = "WPA2/WPA3 Enterprise (802.1X)";
                    else if (t === "wep") securityLabel = "WEP";
                    else securityLabel = "WPA2/WPA3 Personal";
                }

                function applyPending() {
                    const p = Network.pendingAddNetwork;
                    if (p) {
                        ssidInput.text = p.ssid || "";
                        panelWindow.setSecurityFromType(p.securityType);
                        Network.pendingAddNetwork = null;
                    }
                    if (ssidInput.text.length > 0) authForm.focusPrimary();
                    else ssidInput.forceActiveFocus();
                }

                function closeDialog() {
                    ssidInput.text = "";
                    panelWindow.isHidden = false;
                    panelWindow.securityLabel = "WPA2/WPA3 Personal";
                    authForm.reset();
                    Network.clearError();
                    Network.pendingAddNetwork = null;
                    GlobalStates.addNetworkDialogOpen = false;
                }

                Component.onCompleted: Qt.callLater(() => panelWindow.applyPending())
                onVisibleChanged: {
                    if (visible) Qt.callLater(() => panelWindow.applyPending());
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

                // Scrim
                Rectangle {
                    anchors.fill: parent
                    color: Functions.ColorUtils.applyAlpha(Appearance.colors.colLayer0, 0.6)
                    opacity: (GlobalStates.addNetworkDialogOpen && isActive) ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }

                // Dialog Content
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

                        // Icon
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: panelWindow.securityType === "enterprise" ? "verified_user" : "network_wifi"
                            iconSize: 24 * Appearance.effectiveScale
                            color: Appearance.m3colors.m3secondary
                        }

                        // Title
                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 16 * Appearance.effectiveScale
                            horizontalAlignment: Text.AlignHCenter
                            text: I18nService.tr("Add Network")
                            font.pixelSize: Appearance.font.pixelSize.huge
                            font.family: Appearance.font.family.title
                            font.weight: Font.Normal
                            color: Appearance.colors.colOnLayer1
                        }

                        // Message
                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 16 * Appearance.effectiveScale
                            horizontalAlignment: Text.AlignHCenter
                            text: I18nService.tr("Enter the details of the network you want to join.")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.m3colors.m3onSurfaceVariant
                            wrapMode: Text.Wrap
                        }

                        // Scrollable Form Body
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

                                // SSID Input
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 52 * Appearance.effectiveScale
                                    Layout.topMargin: 8 * Appearance.effectiveScale
                                    radius: 8 * Appearance.effectiveScale
                                    color: "transparent"
                                    border.width: ssidInput.input.activeFocus ? Math.max(1, 2 * Appearance.effectiveScale) : Math.max(1, 1 * Appearance.effectiveScale)
                                    border.color: ssidInput.input.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outline

                                    // Floating Label
                                    Rectangle {
                                        x: 12 * Appearance.effectiveScale
                                        y: -8 * Appearance.effectiveScale
                                        width: ssidLabel.width + 8 * Appearance.effectiveScale
                                        height: 16 * Appearance.effectiveScale
                                        color: Appearance.m3colors.m3surfaceContainerHigh

                                        StyledText {
                                            id: ssidLabel
                                            anchors.centerIn: parent
                                            text: I18nService.tr("Network Name")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Medium
                                            color: ssidInput.input.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outline
                                        }
                                    }

                                    StyledTextInput {
                                        id: ssidInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 16 * Appearance.effectiveScale
                                        anchors.rightMargin: 16 * Appearance.effectiveScale
                                        placeholder: I18nService.tr("SSID")
                                        backgroundColor: "transparent"
                                        inputRadius: 0
                                        borderInactiveWidth: 0
                                        showActiveBorder: false
                                        leftMargin: 0
                                        rightMargin: 0
                                        font.pixelSize: Appearance.font.pixelSize.normal
                                    }
                                }

                                // Security Type Selector
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4 * Appearance.effectiveScale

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
                                    showAutoconnect: true
                                    showConnectButton: false
                                    ssid: ssidInput.text
                                    securityType: panelWindow.securityType
                                    hiddenNetwork: panelWindow.isHidden
                                    onEnterPressed: {
                                        if (authForm.canConnect && !Network.wifiConnecting) {
                                            authForm.submit();
                                            panelWindow.closeDialog();
                                        }
                                    }
                                }

                                // Hidden Network Toggle
                                StyledCheckbox {
                                    Layout.fillWidth: true
                                    text: I18nService.tr("Hidden network")
                                    checked: panelWindow.isHidden
                                    onToggled: panelWindow.isHidden = checked
                                    textColor: Appearance.colors.colOnLayer1
                                    font.pixelSize: Appearance.font.pixelSize.normal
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
                                buttonText: I18nService.tr("Connect")
                                colBackground: "transparent"
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colText: Appearance.m3colors.m3primary
                                enabled: authForm.canConnect && !Network.wifiConnecting
                                onClicked: {
                                    authForm.submit();
                                    panelWindow.closeDialog();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
