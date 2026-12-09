import "../../../../core"
import "../../../../services"
import "../../../../widgets"
import "../../../../core/functions" as Functions
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

Dialog {
    id: addNetworkDialog
    parent: root
    anchors.centerIn: parent
    width: Math.min(500 * Appearance.effectiveScale, root.width * 0.9)
    implicitHeight: Math.min(addCol.implicitHeight + 48 * Appearance.effectiveScale, root.height * 0.88)
    padding: 0
    modal: true
    dim: false
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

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

    function openWith(prefillSsid, prefillSecurityType) {
        ssidInput.text = prefillSsid || "";
        if (prefillSecurityType === "open") securityLabel = "Open";
        else if (prefillSecurityType === "owe") securityLabel = "Enhanced Open (OWE)";
        else if (prefillSecurityType === "enterprise") securityLabel = "WPA2/WPA3 Enterprise (802.1X)";
        else if (prefillSecurityType === "wep") securityLabel = "WEP";
        else securityLabel = "WPA2/WPA3 Personal";
        open();
        Qt.callLater(() => {
            if (ssidInput.text.length > 0) dialogAuthForm.focusPrimary();
            else ssidInput.forceActiveFocus();
        });
    }

    onClosed: {
        ssidInput.text = "";
        isHidden = false;
        securityLabel = "WPA2/WPA3 Personal";
        dialogAuthForm.reset();
        Network.clearError();
    }

    background: Rectangle {
        color: Appearance.m3colors.m3surfaceContainerHigh
        radius: Appearance.rounding.card
        border.width: 0

        StyledRectangularShadow {
            target: parent
            z: -1
            offset: Qt.vector2d(0, 8 * Appearance.effectiveScale)
            blur: 20 * Appearance.effectiveScale
            color: Qt.rgba(0, 0, 0, 0.3)
        }
    }

    contentItem: ColumnLayout {
        id: addCol
        anchors.fill: parent
        anchors.margins: 24 * Appearance.effectiveScale
        spacing: 16 * Appearance.effectiveScale

        // Header Section
        ColumnLayout {
            spacing: 12 * Appearance.effectiveScale
            Layout.fillWidth: true

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: addNetworkDialog.securityType === "enterprise" ? "verified_user" : "network_wifi"
                iconSize: 32 * Appearance.effectiveScale
                color: Appearance.colors.colPrimary
            }

            ColumnLayout {
                spacing: 4 * Appearance.effectiveScale
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Add Network"
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Configure Wi-Fi security and credentials."
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                }
            }
        }

        // Scrollable form body
        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(formCol.implicitHeight, root.height * 0.58)
            Layout.maximumHeight: root.height * 0.58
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
                    Layout.preferredHeight: 50 * Appearance.effectiveScale
                    Layout.topMargin: 6 * Appearance.effectiveScale
                    radius: 8 * Appearance.effectiveScale
                    color: "transparent"
                    border.width: ssidInput.input.activeFocus ? Math.max(1, 2 * Appearance.effectiveScale) : Math.max(1, 1 * Appearance.effectiveScale)
                    border.color: ssidInput.input.activeFocus ? Appearance.m3colors.m3primary : Appearance.m3colors.m3outline

                    Rectangle {
                        x: 12 * Appearance.effectiveScale
                        y: -8 * Appearance.effectiveScale
                        width: ssidLabel.width + 8 * Appearance.effectiveScale
                        height: 16 * Appearance.effectiveScale
                        color: Appearance.m3colors.m3surfaceContainerHigh

                        StyledText {
                            id: ssidLabel
                            anchors.centerIn: parent
                            text: "Network Name"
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
                        placeholder: "SSID"
                        backgroundColor: "transparent"
                        inputRadius: 0
                        borderInactiveWidth: 0
                        showActiveBorder: false
                        selectByMouse: true
                    }
                }

                // Security Type Selector
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4 * Appearance.effectiveScale

                    StyledText {
                        text: "Security"
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }

                    StyledComboBox {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 46 * Appearance.effectiveScale
                        searchable: false
                        text: addNetworkDialog.securityLabel
                        model: addNetworkDialog.securityOptions
                        onAccepted: (val) => addNetworkDialog.securityLabel = val
                    }
                }

                // Dynamic Auth Form (Open / PSK / WEP / Enterprise 802.1X)
                WifiAuthForm {
                    id: dialogAuthForm
                    Layout.fillWidth: true
                    compact: false
                    showAutoconnect: true
                    showConnectButton: false
                    ssid: ssidInput.text
                    securityType: addNetworkDialog.securityType
                    hiddenNetwork: addNetworkDialog.isHidden
                }

                // Hidden Network Toggle
                MouseArea {
                    id: hiddenToggleArea
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30 * Appearance.effectiveScale
                    cursorShape: Qt.PointingHandCursor
                    onClicked: addNetworkDialog.isHidden = !addNetworkDialog.isHidden

                    RowLayout {
                        anchors.fill: parent
                        spacing: 8 * Appearance.effectiveScale

                        MaterialSymbol {
                            text: addNetworkDialog.isHidden ? "check_box" : "check_box_outline_blank"
                            iconSize: 20 * Appearance.effectiveScale
                            color: addNetworkDialog.isHidden ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }

                        StyledText {
                            text: "Hidden network"
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnLayer1
                        }

                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }

        // Actions
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4 * Appearance.effectiveScale
            spacing: 12 * Appearance.effectiveScale

            RippleButton {
                buttonText: "Advanced"
                implicitWidth: 96 * Appearance.effectiveScale
                implicitHeight: 40 * Appearance.effectiveScale
                buttonRadius: Appearance.rounding.button
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                onClicked: {
                    Network.openAdvancedSettings();
                    addNetworkDialog.close();
                }
            }

            Item { Layout.fillWidth: true }

            RippleButton {
                buttonText: "Cancel"
                implicitWidth: 92 * Appearance.effectiveScale
                implicitHeight: 40 * Appearance.effectiveScale
                buttonRadius: Appearance.rounding.button
                colBackground: "transparent"
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: addNetworkDialog.close()
            }

            RippleButton {
                buttonText: "Connect"
                implicitWidth: 100 * Appearance.effectiveScale
                implicitHeight: 40 * Appearance.effectiveScale
                buttonRadius: Appearance.rounding.button
                colBackground: Appearance.colors.colPrimary
                colText: Appearance.colors.colOnPrimary
                enabled: dialogAuthForm.canConnect
                opacity: enabled ? 1.0 : 0.5
                onClicked: {
                    dialogAuthForm.submit();
                    addNetworkDialog.close();
                }
            }
        }
    }
}
