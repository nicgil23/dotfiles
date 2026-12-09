import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

                // ── Main View: WiFi Scanning & Management ──
                ColumnLayout {
                    id: mainViewCol
                    Layout.fillWidth: true
                    visible: root.currentView === "main"
                    spacing: 24 * Appearance.effectiveScale

                    // ── Available Networks Header ──
                    StyledText {
                        visible: Network.wifiEnabled && Network.friendlyWifiNetworks.length > 0
                        text: "Available Networks"
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnLayer1
                        Layout.topMargin: 12 * Appearance.effectiveScale
                    }

                    // ── Active WiFi List ──
                    Rectangle {
                        id: activeAreaRect
                        Layout.fillWidth: true
                        Layout.preferredHeight: wifiList.contentHeight + 24 * Appearance.effectiveScale
                        visible: Network.wifiEnabled && Network.friendlyWifiNetworks.length > 0
                        radius: 16 * Appearance.effectiveScale
                        color: Appearance.colors.colLayer1
                        clip: true

                        ListView {
                            id: wifiList
                            anchors.fill: parent
                            anchors.margins: 12 * Appearance.effectiveScale
                            clip: true
                            spacing: 8 * Appearance.effectiveScale
                            model: Network.friendlyWifiNetworks
                            interactive: false 

                            delegate: Item {
                                id: networkItem
                                width: wifiList.width
                                height: networkCol.implicitHeight
                                
                                property bool expanded: false

                                Connections {
                                    target: modelData
                                    function onAskingPasswordChanged() {
                                        if (modelData.askingPassword) {
                                            networkItem.expanded = true;
                                        }
                                    }
                                }

                                onExpandedChanged: {
                                    if (!expanded && modelData.askingPassword) {
                                        modelData.askingPassword = false;
                                    }
                                }

                                ColumnLayout {
                                    id: networkCol
                                    width: parent.width
                                    spacing: 0

                                    RippleButton {
                                        Layout.fillWidth: true
                                        implicitHeight: 64 * Appearance.effectiveScale
                                        buttonRadius: 16 * Appearance.effectiveScale
                                        colBackground: {
                                            if (modelData.active) return Functions.ColorUtils.mix(Appearance.colors.colLayer1, Appearance.colors.colPrimary, 0.85);
                                            if (expanded) return Appearance.colors.colLayer2;
                                            return "transparent";
                                        }
                                        colBackgroundHover: {
                                            if (modelData.active) return colBackground;
                                            if (expanded) return colBackground;
                                            return Appearance.colors.colLayer1Hover;
                                        }
                                            
                                        // Header rounding overlay for expansion joint
                                        Rectangle {
                                            anchors.fill: parent
                                            visible: expanded
                                            color: parent.colBackground
                                            z: -1
                                            radius: 16 * Appearance.effectiveScale
                                            
                                            // Make bottom square
                                            Rectangle {
                                                anchors.bottom: parent.bottom
                                                width: parent.width
                                                height: 16 * Appearance.effectiveScale
                                                color: parent.color
                                            }
                                        }
                                        
                                        onClicked: {
                                            if (modelData.active) {
                                                Network.disconnectWifiNetwork();
                                            } else if (modelData.isSaved || modelData.isOpen) {
                                                Network.connectToWifiNetwork(modelData);
                                            } else {
                                                modelData.askingPassword = !modelData.askingPassword;
                                                if (modelData.askingPassword) {
                                                    mainAuthForm.focusPrimary();
                                                }
                                            }
                                        }


                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 16 * Appearance.effectiveScale
                                            anchors.rightMargin: 16 * Appearance.effectiveScale
                                            spacing: 16 * Appearance.effectiveScale

                                            MaterialSymbol {
                                                text: {
                                                    const s = modelData.strength
                                                    if (s > 80) return "signal_wifi_4_bar"
                                                    if (s > 60) return "network_wifi_3_bar"
                                                    if (s > 40) return "network_wifi_2_bar"
                                                    if (s > 20) return "network_wifi_1_bar"
                                                    return "signal_wifi_0_bar"
                                                }
                                                iconSize: 24 * Appearance.effectiveScale
                                                color: modelData.active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 0
                                                StyledText {
                                                    text: modelData.ssid
                                                    font.pixelSize: Appearance.font.pixelSize.normal
                                                    font.weight: modelData.active ? Font.DemiBold : Font.Normal
                                                    color: Appearance.colors.colOnLayer1
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                StyledText {
                                                    text: {
                                                        if (modelData.active && Network.captivePortal) return "Sign in required · " + modelData.securityLabel;
                                                        if (modelData.active) return "Connected · " + modelData.securityLabel;
                                                        if (modelData.isSaved) return "Saved · " + modelData.securityLabel;
                                                        return modelData.band ? (modelData.securityLabel + " · " + modelData.band) : modelData.securityLabel;
                                                    }
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    color: (modelData.active && Network.captivePortal) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            RowLayout {
                                                spacing: 8 * Appearance.effectiveScale
                                                RippleButton {
                                                    visible: modelData.active && Network.captivePortal
                                                    implicitWidth: mainSignInLabel.implicitWidth + 18 * Appearance.effectiveScale
                                                    implicitHeight: 30 * Appearance.effectiveScale
                                                    buttonRadius: 15 * Appearance.effectiveScale
                                                    colBackground: Appearance.colors.colPrimary
                                                    colBackgroundHover: Qt.darker(Appearance.colors.colPrimary, 1.1)
                                                    onClicked: Network.openCaptivePortal()
                                                    StyledText {
                                                        id: mainSignInLabel
                                                        anchors.centerIn: parent
                                                        text: "Sign in"
                                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                                        font.weight: Font.Medium
                                                        color: Appearance.colors.colOnPrimary
                                                    }
                                                }
                                                MaterialSymbol {
                                                    visible: modelData.active && !Network.captivePortal
                                                    text: "check"
                                                    iconSize: 24 * Appearance.effectiveScale
                                                    color: Appearance.colors.colPrimary
                                                }
                                                MaterialSymbol {
                                                    visible: modelData.isSecure && !modelData.active
                                                    text: modelData.isEnterprise ? "verified_user" : "lock"
                                                    iconSize: 20 * Appearance.effectiveScale
                                                    color: Appearance.colors.colSubtext
                                                }

                                                MaterialSymbol {
                                                    visible: modelData.isSaved && modelData.priority > 0
                                                    text: "push_pin"
                                                    iconSize: 18 * Appearance.effectiveScale
                                                    color: Appearance.colors.colPrimary
                                                    fill: 1
                                                }

                                                RippleButton {
                                                    implicitWidth: 32 * Appearance.effectiveScale
                                                    implicitHeight: 32 * Appearance.effectiveScale
                                                    buttonRadius: 16 * Appearance.effectiveScale
                                                    colBackground: "transparent"
                                                    onClicked: networkItem.expanded = !networkItem.expanded
                                                    contentItem: MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "keyboard_arrow_down"
                                                        iconSize: 20 * Appearance.effectiveScale
                                                        color: Appearance.colors.colSubtext
                                                        rotation: networkItem.expanded ? 180 : 0
                                                        Behavior on rotation { NumberAnimation { duration: 200 } }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ── Expanded Area ──
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: networkItem.expanded ? (expansionCol.implicitHeight + 24 * Appearance.effectiveScale) : 0
                                        clip: true
                                        color: Appearance.colors.colLayer2
                                        radius: 16 * Appearance.effectiveScale
                                        opacity: networkItem.expanded ? 1 : 0
                                        visible: Layout.preferredHeight > 0
                                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                                        Behavior on opacity { NumberAnimation { duration: 200 } }
                                        
                                        // Merge with header by making top square
                                        Rectangle {
                                            width: parent.width
                                            height: 16 * Appearance.effectiveScale
                                            color: parent.color
                                            visible: networkItem.expanded
                                            anchors.top: parent.top
                                            z: 0
                                        }

                                        ColumnLayout {
                                            id: expansionCol
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 12 * Appearance.effectiveScale
                                            spacing: 12 * Appearance.effectiveScale

                                            // ── Mode: UNSAVED / EDITING (Full Auth Form) ──
                                            WifiAuthForm {
                                                id: mainAuthForm
                                                Layout.fillWidth: true
                                                visible: modelData.askingPassword || (!modelData.active && !modelData.isSaved)
                                                compact: false
                                                showAutoconnect: true
                                                showConnectButton: true
                                                showCancelButton: modelData.askingPassword && (modelData.isSaved || modelData.active)
                                                ssid: modelData.ssid
                                                securityType: modelData.securityType
                                                onSubmitted: {
                                                    modelData.askingPassword = false;
                                                    networkItem.expanded = false;
                                                }
                                                onCancelled: {
                                                    modelData.askingPassword = false;
                                                }
                                            }

                                            // ── Mode: SAVED / ACTIVE (Management) ──
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 10 * Appearance.effectiveScale
                                                visible: (modelData.isSaved || modelData.active) && !modelData.askingPassword

                                                StyledText {
                                                    Layout.fillWidth: true
                                                    text: `BSSID: ${modelData.bssid}` + (modelData.band ? ` · ${modelData.band}` : "") + ` · ${modelData.securityLabel}`
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                    elide: Text.ElideRight
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8 * Appearance.effectiveScale

                                                    RippleButton {
                                                        buttonText: "Advanced"
                                                        implicitWidth: 88 * Appearance.effectiveScale
                                                        implicitHeight: 36 * Appearance.effectiveScale
                                                        buttonRadius: 18 * Appearance.effectiveScale
                                                        colBackground: Appearance.colors.colLayer1
                                                        onClicked: Network.openAdvancedSettings()
                                                    }

                                                    Item { Layout.fillWidth: true }

                                                    RippleButton {
                                                        buttonText: "Forget"
                                                        implicitWidth: 76 * Appearance.effectiveScale
                                                        implicitHeight: 36 * Appearance.effectiveScale
                                                        buttonRadius: 18 * Appearance.effectiveScale
                                                        colBackground: Appearance.m3colors.m3error
                                                        colText: Appearance.m3colors.m3onError
                                                        onClicked: Network.forgetNetwork(modelData.ssid)
                                                    }

                                                    RippleButton {
                                                        buttonText: "Edit"
                                                        implicitWidth: 66 * Appearance.effectiveScale
                                                        implicitHeight: 36 * Appearance.effectiveScale
                                                        buttonRadius: 18 * Appearance.effectiveScale
                                                        colBackground: Appearance.colors.colLayer1
                                                        onClicked: {
                                                            modelData.askingPassword = true;
                                                            Qt.callLater(() => mainAuthForm.focusPrimary());
                                                        }
                                                    }

                                                    RippleButton {
                                                        buttonText: "Pin"
                                                        implicitWidth: 56 * Appearance.effectiveScale
                                                        implicitHeight: 36 * Appearance.effectiveScale
                                                        buttonRadius: 18 * Appearance.effectiveScale
                                                        colBackground: modelData.priority > 0 ? Appearance.colors.colPrimary : Appearance.colors.colLayer1
                                                        colText: modelData.priority > 0 ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                                                        onClicked: Network.setPriority(modelData.ssid, modelData.priority > 0 ? 0 : 100)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } // End activeAreaRect

                    // ── Offline State ──
                    ColumnLayout {
                        id: offlineContent
                        Layout.fillWidth: true
                        Layout.preferredHeight: 300 * Appearance.effectiveScale
                        visible: !Network.wifiEnabled
                        spacing: 16 * Appearance.effectiveScale
                        
                        Item { Layout.fillHeight: true }
                        
                        MaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            text: "wifi_off"
                            iconSize: 64 * Appearance.effectiveScale
                            color: Appearance.colors.colSubtext
                        }
                        
                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignHCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: "WiFi is turned off"
                            font.pixelSize: Appearance.font.pixelSize.large
                            color: Appearance.colors.colSubtext
                        }
                        
                        Item { Layout.fillHeight: true }
                    }
                } // End mainViewCol

