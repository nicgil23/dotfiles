import "../../core"
import "../../core/functions" as Functions
import "../../services"
import "../../widgets"
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

/**
 * Functional Wi-Fi network selection panel.
 * Shows real networks using nmcli scanning.
 */
Rectangle {
    id: root
    signal dismiss()
    
    color: Appearance.colors.colLayer0
    radius: Appearance.rounding.panel

    // Block clicks from leaking through to the header
    MouseArea {
        anchors.fill: parent
        onPressed: (mouse) => mouse.accepted = true
    }


    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14 * Appearance.effectiveScale
        spacing: 12 * Appearance.effectiveScale

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 12 * Appearance.effectiveScale

            RippleButton {
                implicitWidth: 36 * Appearance.effectiveScale
                implicitHeight: 36 * Appearance.effectiveScale
                buttonRadius: 18 * Appearance.effectiveScale
                colBackground: Appearance.colors.colLayer2
                onClicked: root.dismiss()
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: 20 * Appearance.effectiveScale
                    color: Appearance.m3colors.m3onSurface
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: "Connect to Wi-Fi"
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3onSurface
            }

            // Refresh Button
            RippleButton {
                implicitWidth: 36 * Appearance.effectiveScale
                implicitHeight: 36 * Appearance.effectiveScale
                buttonRadius: 18 * Appearance.effectiveScale
                colBackground: Appearance.colors.colLayer2
                onClicked: Network.rescanWifi()
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: 18 * Appearance.effectiveScale
                    color: Appearance.m3colors.m3onSurface
                    
                    RotationAnimation on rotation {
                        id: refreshAnim
                        from: 0
                        to: 360
                        duration: 1000
                        loops: Animation.Infinite
                        running: Network.wifiScanning
                    }
                }
            }

            // WiFi Power Toggle
            RippleButton {
                implicitWidth: 56 * Appearance.effectiveScale
                implicitHeight: 36 * Appearance.effectiveScale
                buttonRadius: 18 * Appearance.effectiveScale
                colBackground: Network.wifiEnabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer2
                colBackgroundHover: Network.wifiEnabled ? Qt.darker(Appearance.colors.colPrimary, 1.12) : Appearance.colors.colLayer2Hover
                onClicked: Network.toggleWifi()
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: Network.wifiEnabled ? "wifi" : "wifi_off"
                    iconSize: 18 * Appearance.effectiveScale
                    color: Network.wifiEnabled ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3onSurface
                }
            }
        }

        // Separator
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Appearance.m3colors.m3outlineVariant
        }

        // Network list
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 12 * Appearance.effectiveScale
            color: "transparent"
            clip: true

            ListView {
                id: wifiList
                anchors.fill: parent
                anchors.margins: 4 * Appearance.effectiveScale
                clip: true
                spacing: 2 * Appearance.effectiveScale
                model: Network.friendlyWifiNetworks

                delegate: Item {
                    id: delegateRoot
                    required property var modelData
                    required property int index
                    width: wifiList.width
                    height: delegateCol.implicitHeight

                    ColumnLayout {
                        id: delegateCol
                        anchors.fill: parent
                        spacing: 0

                        RippleButton {
                            id: networkItem
                            Layout.fillWidth: true
                            implicitHeight: 56 * Appearance.effectiveScale
                            buttonRadius: 16 * Appearance.effectiveScale
                            colBackground: {
                                if (delegateRoot.modelData.active) return Functions.ColorUtils.mix(Appearance.colors.colLayer0, Appearance.colors.colPrimary, 0.85);
                                if (delegateRoot.modelData.askingPassword) return Appearance.colors.colLayer2;
                                return "transparent";
                            }
                            colBackgroundHover: {
                                if (delegateRoot.modelData.active) return colBackground;
                                if (delegateRoot.modelData.askingPassword) return colBackground;
                                return Appearance.colors.colLayer0Hover;
                            }
                            onClicked: {
                                if (delegateRoot.modelData.active) {
                                    Network.disconnectWifiNetwork();
                                } else if (delegateRoot.modelData.isSaved || delegateRoot.modelData.isOpen) {
                                    Network.connectToWifiNetwork(delegateRoot.modelData);
                                } else {
                                    delegateRoot.modelData.askingPassword = !delegateRoot.modelData.askingPassword;
                                    if (delegateRoot.modelData.askingPassword) {
                                        quickAuthForm.focusPrimary();
                                    }
                                }
                            }

                            // Header rounding overlay for expansion joint
                            Rectangle {
                                anchors.fill: parent
                                visible: delegateRoot.modelData.askingPassword
                                color: parent.colBackground
                                z: -1
                                radius: 16 * Appearance.effectiveScale
                                
                                // Make bottom square
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: 12 * Appearance.effectiveScale
                                    color: parent.color
                                }
                            }

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12 * Appearance.effectiveScale
                                anchors.rightMargin: 12 * Appearance.effectiveScale
                                spacing: 12 * Appearance.effectiveScale

                                MaterialSymbol {
                                    text: {
                                        const s = delegateRoot.modelData.strength
                                        if (s > 80) return "signal_wifi_4_bar"
                                        if (s > 60) return "network_wifi_3_bar"
                                        if (s > 40) return "network_wifi_2_bar"
                                        if (s > 20) return "network_wifi_1_bar"
                                        return "signal_wifi_0_bar"
                                    }
                                    iconSize: 22 * Appearance.effectiveScale
                                    color: (delegateRoot.modelData.active || delegateRoot.modelData.askingPassword) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    StyledText {
                                        text: delegateRoot.modelData.ssid
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                    StyledText {
                                        text: {
                                            const m = delegateRoot.modelData;
                                            if (m.active && Network.captivePortal) return "Sign in required";
                                            if (m.active) return "Connected · " + m.securityLabel;
                                            if (m.isSaved) return "Saved · " + m.securityLabel;
                                            return m.band ? (m.securityLabel + " · " + m.band) : m.securityLabel;
                                        }
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: (delegateRoot.modelData.active && Network.captivePortal)
                                            ? Appearance.colors.colPrimary
                                            : Appearance.colors.colSubtext
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                }

                                RippleButton {
                                    visible: delegateRoot.modelData.active && Network.captivePortal
                                    implicitWidth: signInLabel.implicitWidth + 16 * Appearance.effectiveScale
                                    implicitHeight: 28 * Appearance.effectiveScale
                                    buttonRadius: 14 * Appearance.effectiveScale
                                    colBackground: Appearance.colors.colPrimary
                                    colBackgroundHover: Qt.darker(Appearance.colors.colPrimary, 1.1)
                                    onClicked: Network.openCaptivePortal()

                                    StyledText {
                                        id: signInLabel
                                        anchors.centerIn: parent
                                        text: "Sign in"
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colOnPrimary
                                    }
                                }

                                MaterialSymbol {
                                    visible: delegateRoot.modelData.active && !Network.captivePortal
                                    text: "check"
                                    iconSize: 20 * Appearance.effectiveScale
                                    color: Appearance.colors.colPrimary
                                }

                                MaterialSymbol {
                                    visible: delegateRoot.modelData.isSecure && !delegateRoot.modelData.active
                                    text: delegateRoot.modelData.isEnterprise ? "verified_user" : "lock"
                                    iconSize: 18 * Appearance.effectiveScale
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        // Authentication entry area (PSK / WEP / Enterprise)
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: delegateRoot.modelData.askingPassword ? (quickAuthForm.implicitHeight + 22 * Appearance.effectiveScale) : 0

                            visible: Layout.preferredHeight > 0
                            clip: true
                            color: Appearance.colors.colLayer2
                            radius: 16 * Appearance.effectiveScale
                            opacity: delegateRoot.modelData.askingPassword ? 1 : 0
                            Behavior on Layout.preferredHeight { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 200 } }

                            // Merge with header by making top square
                            Rectangle {
                                width: parent.width
                                height: 12 * Appearance.effectiveScale
                                color: parent.color
                                visible: delegateRoot.modelData.askingPassword
                                anchors.top: parent.top
                                z: 0
                            }

                            WifiAuthForm {
                                id: quickAuthForm
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10 * Appearance.effectiveScale
                                compact: true
                                showAutoconnect: false
                                showConnectButton: true
                                showMoreOptions: true
                                ssid: delegateRoot.modelData.ssid
                                securityType: delegateRoot.modelData.securityType

                                onSubmitted: {
                                    delegateRoot.modelData.askingPassword = false;
                                }
                                onMoreOptionsClicked: {
                                    delegateRoot.modelData.askingPassword = false;
                                    GlobalStates.settingsPageIndex = 0;
                                    GlobalStates.activateSettings();
                                    Network.requestAddNetworkDialog(delegateRoot.modelData.ssid, delegateRoot.modelData.securityType);
                                    root.dismiss();
                                }
                            }
                        }
                    }
                }


            }
        }

        // Footer
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Appearance.m3colors.m3outlineVariant
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8 * Appearance.effectiveScale

            RippleButton {
                implicitWidth: detailsText.implicitWidth + (24 * Appearance.effectiveScale)
                implicitHeight: 36 * Appearance.effectiveScale
                buttonRadius: height / 2
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: {
                    GlobalStates.settingsPageIndex = 0;
                    GlobalStates.activateSettings();
                }
                StyledText {
                    id: detailsText
                    anchors.centerIn: parent
                    text: "Details"
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.m3colors.m3onSurface
                }
            }

            Item { Layout.fillWidth: true }

            RippleButton {
                implicitWidth: doneText.implicitWidth + (24 * Appearance.effectiveScale)
                implicitHeight: 36 * Appearance.effectiveScale
                buttonRadius: height / 2
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Qt.darker(Appearance.colors.colPrimary, 1.1)
                onClicked: root.dismiss()
                StyledText {
                    id: doneText
                    anchors.centerIn: parent
                    text: "Done"
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }
}
