import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "../core"
import "../services"
import "."

/**
 * Reusable Material 3 Wi-Fi authentication form.
 * Supports Open/OWE, WEP, WPA2/WPA3 Personal (PSK), and WPA2/WPA3 Enterprise (802.1X).
 */
ColumnLayout {
    id: root

    property string ssid: ""
    property string securityType: "psk" // "open", "owe", "wep", "psk", "enterprise"
    property bool compact: false
    property bool showAutoconnect: true
    property bool showConnectButton: true
    property bool showCancelButton: false
    property bool showMoreOptions: false
    property bool hiddenNetwork: false

    property bool autoconnect: true
    property bool showPassword: false
    property bool showCertSection: false

    property string eapMethod: "PEAP"      // "PEAP", "TTLS", "PWD", "TLS"
    property string phase2Auth: "MSCHAPv2" // "MSCHAPv2", "PAP", "GTC"
    property bool useSystemCaCerts: true

    readonly property bool isOpen: securityType === "open" || securityType === "owe"
    readonly property bool isEnterprise: securityType === "enterprise"
    readonly property bool isPskOrWep: securityType === "psk" || securityType === "wep"
    readonly property bool needsPhase2: isEnterprise && (eapMethod === "PEAP" || eapMethod === "TTLS")
    readonly property bool isTls: isEnterprise && eapMethod === "TLS"
    readonly property string currentPassword: passwordInput.text

    readonly property int fieldHeight: (compact ? 40 : 48) * Appearance.effectiveScale
    readonly property int fieldRadius: (compact ? 14 : 12) * Appearance.effectiveScale

    readonly property bool canConnect: {
        if (ssid.trim().length === 0) return false;
        if (isOpen) return true;
        if (isPskOrWep) return passwordInput.text.length > 0;
        if (isEnterprise) {
            if (identityInput.text.trim().length === 0) return false;
            if (isTls) return clientCertInput.text.trim().length > 0 && privateKeyInput.text.trim().length > 0;
            return passwordInput.text.length > 0;
        }
        return false;
    }

    signal submitted()
    signal cancelled()
    signal moreOptionsClicked()
    signal enterPressed()

    spacing: (compact ? 8 : 12) * Appearance.effectiveScale

    onEapMethodChanged: {
        if (eapMethod === "TTLS" && phase2Auth === "MSCHAPv2") {
            phase2Auth = "PAP";
        } else if (eapMethod === "PEAP" && phase2Auth === "PAP") {
            phase2Auth = "MSCHAPv2";
        }
    }

    function focusPrimary() {
        if (isEnterprise) {
            identityInput.forceActiveFocus();
        } else if (isPskOrWep) {
            passwordInput.forceActiveFocus();
        }
    }

    function reset() {
        identityInput.text = "";
        anonIdentityInput.text = "";
        passwordInput.text = "";
        caCertInput.text = "";
        domainMatchInput.text = "";
        clientCertInput.text = "";
        privateKeyInput.text = "";
        showPassword = false;
        showCertSection = false;
        autoconnect = true;
        eapMethod = "PEAP";
        phase2Auth = "MSCHAPv2";
        useSystemCaCerts = true;
    }

    function submit() {
        if (!canConnect) return;
        const targetSsid = ssid.trim();
        if (isEnterprise) {
            Network.connectEnterprise({
                ssid: targetSsid,
                eap: eapMethod.toLowerCase(),
                phase2Auth: needsPhase2 ? phase2Auth.toLowerCase() : "",
                identity: identityInput.text.trim(),
                anonymousIdentity: anonIdentityInput.text.trim(),
                password: passwordInput.text,
                caCertPath: caCertInput.text.trim(),
                domainSuffixMatch: domainMatchInput.text.trim(),
                useSystemCaCerts: useSystemCaCerts,
                clientCertPath: isTls ? clientCertInput.text.trim() : "",
                privateKeyPath: isTls ? privateKeyInput.text.trim() : "",
                hidden: hiddenNetwork,
                autoconnect: autoconnect
            });
        } else {
            Network.connectWithPassword(
                targetSsid,
                isOpen ? "" : passwordInput.text,
                hiddenNetwork,
                autoconnect,
                securityType
            );
        }
        passwordInput.text = "";
        submitted();
    }

    // ── Inline Error Banner ──
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: errRow.implicitHeight + 12 * Appearance.effectiveScale
        visible: Network.lastError.length > 0 && (Network.lastErrorSsid === root.ssid || root.ssid === "")
        radius: 10 * Appearance.effectiveScale
        color: Qt.rgba(Appearance.m3colors.m3error.r, Appearance.m3colors.m3error.g, Appearance.m3colors.m3error.b, 0.14)
        border.width: 1
        border.color: Qt.rgba(Appearance.m3colors.m3error.r, Appearance.m3colors.m3error.g, Appearance.m3colors.m3error.b, 0.45)

        RowLayout {
            id: errRow
            anchors.fill: parent
            anchors.margins: 8 * Appearance.effectiveScale
            spacing: 8 * Appearance.effectiveScale

            MaterialSymbol {
                text: "error_outline"
                iconSize: 16 * Appearance.effectiveScale
                color: Appearance.m3colors.m3error
            }
            StyledText {
                Layout.fillWidth: true
                text: Network.lastError
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.m3colors.m3error
                wrapMode: Text.Wrap
            }
        }
    }

    // ── Enterprise: EAP Method & Phase 2 ──
    RowLayout {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale
        visible: root.isEnterprise

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4 * Appearance.effectiveScale
            StyledText {
                visible: !root.compact
                text: "EAP Method"
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
            StyledComboBox {
                Layout.fillWidth: true
                Layout.preferredHeight: root.fieldHeight
                searchable: false
                text: root.eapMethod
                model: root.compact ? ["PEAP", "TTLS", "PWD"] : ["PEAP", "TTLS", "PWD", "TLS"]
                onAccepted: (val) => root.eapMethod = val
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4 * Appearance.effectiveScale
            visible: root.needsPhase2
            StyledText {
                visible: !root.compact
                text: "Phase 2 Auth"
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
            StyledComboBox {
                Layout.fillWidth: true
                Layout.preferredHeight: root.fieldHeight
                searchable: false
                text: root.phase2Auth
                model: root.eapMethod === "TTLS" ? ["PAP", "MSCHAPv2", "GTC"] : ["MSCHAPv2", "GTC"]
                onAccepted: (val) => root.phase2Auth = val
            }
        }
    }

    // ── Enterprise: Identity ──
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: root.fieldHeight
        visible: root.isEnterprise
        radius: root.fieldRadius
        color: Appearance.colors.colLayer1
        border.color: identityInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
        border.width: Math.max(1, 1 * Appearance.effectiveScale)

        StyledTextInput {
            id: identityInput
            anchors.fill: parent
            leftMargin: 12
            rightMargin: 12
            backgroundColor: "transparent"
            inputRadius: 0
            borderInactiveWidth: 0
            showActiveBorder: false
            font.pixelSize: root.compact ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.normal
            placeholder: "Identity (e.g. user@ucm.es)"
            selectByMouse: true
            onAccepted: {
                if (!root.isTls) passwordInput.forceActiveFocus();
            }
        }
    }

    // ── Enterprise TLS: Client Cert & Private Key ──
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale
        visible: root.isTls && !root.compact

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.fieldHeight
            radius: root.fieldRadius
            color: Appearance.colors.colLayer1
            border.color: clientCertInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
            border.width: Math.max(1, 1 * Appearance.effectiveScale)

            StyledTextInput {
                id: clientCertInput
                anchors.fill: parent
                leftMargin: 12
                rightMargin: 12
                backgroundColor: "transparent"
                inputRadius: 0
                borderInactiveWidth: 0
                showActiveBorder: false
                font.pixelSize: Appearance.font.pixelSize.small
                placeholder: "Client certificate path (.pem / .crt)"
                selectByMouse: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.fieldHeight
            radius: root.fieldRadius
            color: Appearance.colors.colLayer1
            border.color: privateKeyInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
            border.width: Math.max(1, 1 * Appearance.effectiveScale)

            StyledTextInput {
                id: privateKeyInput
                anchors.fill: parent
                leftMargin: 12
                rightMargin: 12
                backgroundColor: "transparent"
                inputRadius: 0
                borderInactiveWidth: 0
                showActiveBorder: false
                font.pixelSize: Appearance.font.pixelSize.small
                placeholder: "Private key path (.key / .pem)"
                selectByMouse: true
            }
        }
    }

    // ── Password Field (PSK, WEP, and Enterprise) ──
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: root.fieldHeight
        visible: !root.isOpen
        radius: root.fieldRadius
        color: Appearance.colors.colLayer1
        border.color: passwordInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
        border.width: Math.max(1, 1 * Appearance.effectiveScale)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12 * Appearance.effectiveScale
            anchors.rightMargin: 4 * Appearance.effectiveScale
            spacing: 6 * Appearance.effectiveScale

            StyledTextInput {
                id: passwordInput
                Layout.fillWidth: true
                Layout.fillHeight: true
                leftMargin: 0
                rightMargin: 0
                backgroundColor: "transparent"
                inputRadius: 0
                borderInactiveWidth: 0
                showActiveBorder: false
                font.pixelSize: root.compact ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.normal
                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                selectByMouse: true
                placeholder: root.isTls
                    ? "Private key password (optional)"
                    : (root.securityType === "wep" ? "Enter WEP key..." : "Enter password...")
                onAccepted: {
                    if (!root.canConnect) return;
                    if (root.showConnectButton) root.submit();
                    else root.enterPressed();
                }
            }

            RippleButton {
                implicitWidth: 32 * Appearance.effectiveScale
                implicitHeight: 32 * Appearance.effectiveScale
                buttonRadius: 16 * Appearance.effectiveScale
                colBackground: "transparent"
                onClicked: root.showPassword = !root.showPassword
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.showPassword ? "visibility_off" : "visibility"
                    iconSize: 18 * Appearance.effectiveScale
                    color: root.showPassword ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
            }
        }
    }

    // ── Enterprise: Collapsible Certificate & Advanced Options (non-compact) ──
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale
        visible: root.isEnterprise && !root.compact

        RippleButton {
            Layout.fillWidth: true
            implicitHeight: 34 * Appearance.effectiveScale
            buttonRadius: 10 * Appearance.effectiveScale
            colBackground: "transparent"
            colBackgroundHover: Appearance.colors.colLayer1Hover
            onClicked: root.showCertSection = !root.showCertSection

            contentItem: RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4 * Appearance.effectiveScale
                anchors.rightMargin: 4 * Appearance.effectiveScale
                spacing: 8 * Appearance.effectiveScale

                MaterialSymbol {
                    text: "verified_user"
                    iconSize: 16 * Appearance.effectiveScale
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    text: "Certificate & Domain (Optional)"
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
                MaterialSymbol {
                    text: "keyboard_arrow_down"
                    iconSize: 18 * Appearance.effectiveScale
                    color: Appearance.colors.colSubtext
                    rotation: root.showCertSection ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: 180 } }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8 * Appearance.effectiveScale
            visible: root.showCertSection

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.fieldHeight
                radius: root.fieldRadius
                color: Appearance.colors.colLayer1
                border.color: anonIdentityInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                border.width: Math.max(1, 1 * Appearance.effectiveScale)

                StyledTextInput {
                    id: anonIdentityInput
                    anchors.fill: parent
                    leftMargin: 12
                    rightMargin: 12
                    backgroundColor: "transparent"
                    inputRadius: 0
                    borderInactiveWidth: 0
                    showActiveBorder: false
                    font.pixelSize: Appearance.font.pixelSize.small
                    placeholder: "Anonymous identity (optional)"
                    selectByMouse: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.fieldHeight
                radius: root.fieldRadius
                color: Appearance.colors.colLayer1
                border.color: domainMatchInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                border.width: Math.max(1, 1 * Appearance.effectiveScale)

                StyledTextInput {
                    id: domainMatchInput
                    anchors.fill: parent
                    leftMargin: 12
                    rightMargin: 12
                    backgroundColor: "transparent"
                    inputRadius: 0
                    borderInactiveWidth: 0
                    showActiveBorder: false
                    font.pixelSize: Appearance.font.pixelSize.small
                    placeholder: "Domain suffix match (e.g. ucm.es)"
                    selectByMouse: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: root.fieldHeight
                radius: root.fieldRadius
                color: Appearance.colors.colLayer1
                border.color: caCertInput.input.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                border.width: Math.max(1, 1 * Appearance.effectiveScale)

                StyledTextInput {
                    id: caCertInput
                    anchors.fill: parent
                    leftMargin: 12
                    rightMargin: 12
                    backgroundColor: "transparent"
                    inputRadius: 0
                    borderInactiveWidth: 0
                    showActiveBorder: false
                    font.pixelSize: Appearance.font.pixelSize.small
                    placeholder: "CA certificate path (optional .pem/.crt)"
                    selectByMouse: true
                }
            }

            // Use system CA certs toggle
            MouseArea {
                Layout.fillWidth: true
                Layout.preferredHeight: 30 * Appearance.effectiveScale
                cursorShape: Qt.PointingHandCursor
                visible: caCertInput.text.trim().length === 0
                onClicked: root.useSystemCaCerts = !root.useSystemCaCerts

                RowLayout {
                    anchors.fill: parent
                    spacing: 8 * Appearance.effectiveScale

                    MaterialSymbol {
                        text: root.useSystemCaCerts ? "check_box" : "check_box_outline_blank"
                        iconSize: 18 * Appearance.effectiveScale
                        color: root.useSystemCaCerts ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: "Use system CA certificates"
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colSubtext
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: caCertInput.text.trim().length === 0 && !root.useSystemCaCerts
                text: "Warning: connecting without CA validation is less secure."
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.m3colors.m3error
                wrapMode: Text.Wrap
            }
        }
    }

    // ── Autoconnect Checkbox ──
    MouseArea {
        Layout.fillWidth: true
        Layout.preferredHeight: 30 * Appearance.effectiveScale
        visible: root.showAutoconnect
        cursorShape: Qt.PointingHandCursor
        onClicked: root.autoconnect = !root.autoconnect

        RowLayout {
            anchors.fill: parent
            spacing: 8 * Appearance.effectiveScale

            MaterialSymbol {
                text: root.autoconnect ? "check_box" : "check_box_outline_blank"
                iconSize: 20 * Appearance.effectiveScale
                color: root.autoconnect ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
            StyledText {
                text: "Connect automatically"
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
            Item { Layout.fillWidth: true }
        }
    }

    // ── Action Row (More options + Connect) ──
    RowLayout {
        Layout.fillWidth: true
        spacing: 8 * Appearance.effectiveScale
        visible: root.showConnectButton || root.showMoreOptions

        RippleButton {
            visible: root.showMoreOptions && root.isEnterprise
            implicitWidth: moreText.implicitWidth + 20 * Appearance.effectiveScale
            implicitHeight: (root.compact ? 36 : 38) * Appearance.effectiveScale
            buttonRadius: height / 2
            colBackground: Appearance.colors.colLayer1
            colBackgroundHover: Appearance.colors.colLayer1Hover
            onClicked: root.moreOptionsClicked()

            StyledText {
                id: moreText
                anchors.centerIn: parent
                text: "More options"
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnLayer1
            }
        }

        Item { Layout.fillWidth: true }

        RippleButton {
            visible: root.showCancelButton
            implicitWidth: 84 * Appearance.effectiveScale
            implicitHeight: (root.compact ? 36 : 38) * Appearance.effectiveScale
            buttonRadius: height / 2
            colBackground: Appearance.colors.colLayer1
            colBackgroundHover: Appearance.colors.colLayer1Hover
            onClicked: root.cancelled()

            StyledText {
                anchors.centerIn: parent
                text: "Cancel"
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnLayer1
            }
        }

        RippleButton {
            visible: root.showConnectButton
            implicitWidth: (root.compact ? 88 : 104) * Appearance.effectiveScale
            implicitHeight: (root.compact ? 36 : 38) * Appearance.effectiveScale
            buttonRadius: height / 2
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Qt.darker(Appearance.colors.colPrimary, 1.1)
            enabled: root.canConnect && !Network.wifiConnecting
            opacity: enabled ? 1.0 : 0.5
            onClicked: root.submit()

            StyledText {
                anchors.centerIn: parent
                text: Network.wifiConnecting ? "..." : "Connect"
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: Appearance.colors.colOnPrimary
            }
        }
    }
}
