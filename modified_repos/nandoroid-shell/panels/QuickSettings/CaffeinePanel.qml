import "../../core"
import "../../core/functions" as Functions
import "../../services"
import "../../widgets"
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

/**
 * CaffeinePanel - Android 16 / M3 floating dialog style details panel for Inactivity & Sleep modes.
 * Three modes: Normal / Keep Awake / AFK (Screen OFF).
 */
Item {
    id: root

    anchors.fill: parent

    property bool isActive: true
    property bool navEngaged: false
    property bool inheritedNav: false
    property int navIndex: 0

    property int currentMode: Config.ready ? (Config.options.quickSettings.caffeineMode || (Config.options.quickSettings.caffeineActive ? 1 : 0)) : 0
    signal setMode(int modeId)
    signal dismiss()

    readonly property var modes: [
        {
            modeId: 0,
            name: "Normal Inactivity",
            icon: "coffee",
            description: "Standard timers (dim 5m, screen off 6m, suspend 10m)."
        },
        {
            modeId: 1,
            name: "Keep Awake (Screen ON)",
            icon: "kettle",
            description: "Screen stays ON indefinitely. Never suspends."
        },
        {
            modeId: 2,
            name: "AFK Mode (Screen OFF)",
            icon: "visibility_off",
            description: "Turns screen OFF immediately. System stays active."
        }
    ]

    Component.onCompleted: {
        root.navEngaged = root.inheritedNav;
        for (var i = 0; i < root.modes.length; i++) {
            if (root.modes[i].modeId === root.currentMode) { root.navIndex = i; break; }
        }
        root.forceActiveFocus();
        Qt.callLater(() => root.syncNavRing());
    }

    function syncNavRing() {
        if (!root.navEngaged) {
            navRing.visible = false;
            return;
        }

        let targetItem = root.navIndex < modeRepeater.count
            ? modeRepeater.itemAt(root.navIndex)
            : doneBtn;

        if (targetItem) {
            let p = targetItem.mapToItem(dialogBg, 0, 0);
            let newX = p.x - 4 * Appearance.effectiveScale;
            let newY = p.y - 4 * Appearance.effectiveScale;
            let newW = targetItem.width + 8 * Appearance.effectiveScale;
            let newH = targetItem.height + 8 * Appearance.effectiveScale;
            let newR = targetItem.buttonRadius ? targetItem.buttonRadius + 4 * Appearance.effectiveScale : 12 * Appearance.effectiveScale;

            if (!navRing.visible) {
                navRing.enableAnimation = false;
                navRing.x = newX;
                navRing.y = newY;
                navRing.width = newW;
                navRing.height = newH;
                navRing.radius = newR;
                Qt.callLater(() => { navRing.enableAnimation = true; });
            } else {
                navRing.enableAnimation = true;
                navRing.x = newX;
                navRing.y = newY;
                navRing.width = newW;
                navRing.height = newH;
                navRing.radius = newR;
            }

            navRing.visible = root.activeFocus && root.navEngaged;
        }
    }

    onActiveFocusChanged: {
        if (root.activeFocus) Qt.callLater(() => root.syncNavRing());
        else navRing.visible = false;
    }

    focus: true
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape) { root.dismiss(); event.accepted = true; return; }

        let totalItems = modeRepeater.count + 1;
        root.navEngaged = true;
        if (event.key === Qt.Key_Up) {
            if (root.navIndex > 0) { root.navIndex--; root.syncNavRing(); }
            event.accepted = true;
        } else if (event.key === Qt.Key_Down) {
            if (root.navIndex < totalItems - 1) { root.navIndex++; root.syncNavRing(); }
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Space) {
            let targetItem = root.navIndex < modeRepeater.count
                ? modeRepeater.itemAt(root.navIndex)
                : doneBtn;
            if (targetItem) {
                if (targetItem.clicked) targetItem.clicked();
                else if (targetItem.toggleAction) targetItem.toggleAction();
            }
            event.accepted = true;
        }
    }

    // --- Scrim (Click outside to close) ---
    Rectangle {
        anchors.fill: parent
        color: Functions.ColorUtils.applyAlpha(Appearance.colors.colLayer0, 0.6)
        radius: Appearance.rounding.panel
        opacity: root.isActive ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        MouseArea {
            anchors.fill: parent
            onWheel: (wheel) => wheel.accepted = true
            hoverEnabled: true
            onClicked: root.dismiss()
        }
    }

    // --- Dialog Container ---
    Rectangle {
        id: dialogBg
        width: Math.min(parent.width - 24 * Appearance.effectiveScale, 380 * Appearance.effectiveScale)
        height: Math.min(parent.height - 48 * Appearance.effectiveScale, contentCol.implicitHeight + 48 * Appearance.effectiveScale)
        anchors.centerIn: parent
        radius: 28 * Appearance.effectiveScale
        color: Appearance.m3colors.m3surfaceContainerHigh
        clip: true

        opacity: root.isActive ? 1 : 0
        scale: root.isActive ? 1 : 0.95
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        StyledRectangularShadow { target: dialogBg; z: -1 }

        // Trap clicks inside dialog
        MouseArea {
            anchors.fill: parent
            onWheel: (wheel) => wheel.accepted = true
            hoverEnabled: true
        }

        // --- Keyboard Focus Ring ---
        Rectangle {
            id: navRing
            property bool enableAnimation: false
            visible: false
            z: 999
            color: "transparent"
            border.width: Math.max(1, 2 * Appearance.effectiveScale)
            border.color: Appearance.m3colors.m3primary
            opacity: 0.9
            radius: 12 * Appearance.effectiveScale

            Behavior on x { enabled: navRing.enableAnimation; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: navRing.enableAnimation; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on width { enabled: navRing.enableAnimation; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on height { enabled: navRing.enableAnimation; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on radius { enabled: navRing.enableAnimation; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }

        ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: 24 * Appearance.effectiveScale
            spacing: 16 * Appearance.effectiveScale

            // Header: Title
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "Inactivity & Sleep"
                    font.pixelSize: Appearance.font.pixelSize.huge
                    font.family: Appearance.font.family.title
                    font.weight: Font.Normal
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.topMargin: 4 * Appearance.effectiveScale
                    horizontalAlignment: Text.AlignHCenter
                    text: "Choose screen & suspend behavior"
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
            }

            // List of modes
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 16 * Appearance.effectiveScale
                Layout.preferredHeight: Math.min(modeList.implicitHeight, 300 * Appearance.effectiveScale)
                clip: true
                contentWidth: width
                contentHeight: modeList.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: modeList
                    width: parent.width
                    spacing: 4 * Appearance.effectiveScale

                    Repeater {
                        id: modeRepeater
                        model: root.modes

                        delegate: RippleButton {
                            id: modeItem
                            required property var modelData
                            width: modeList.width
                            implicitHeight: 64 * Appearance.effectiveScale
                            buttonRadius: 28 * Appearance.effectiveScale

                            readonly property bool isSelected: root.currentMode === modelData.modeId
                            colBackground: isSelected ? Appearance.colors.colPrimaryContainer : "transparent"
                            colBackgroundHover: isSelected ? Qt.darker(Appearance.colors.colPrimaryContainer, 1.1) : Appearance.colors.colLayer0Hover

                            onYChanged: if (root.navEngaged) Qt.callLater(() => root.syncNavRing())

                            function toggleAction() {
                                root.setMode(modelData.modeId);
                            }

                            onClicked: toggleAction()

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 24 * Appearance.effectiveScale
                                anchors.rightMargin: 24 * Appearance.effectiveScale
                                spacing: 16 * Appearance.effectiveScale

                                MaterialSymbol {
                                    text: modeItem.modelData.icon
                                    iconSize: 24 * Appearance.effectiveScale
                                    fill: modeItem.isSelected ? 1 : 0
                                    color: modeItem.isSelected ? Appearance.m3colors.m3onPrimaryContainer : Appearance.colors.colOnLayer1
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2 * Appearance.effectiveScale

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modeItem.modelData.name
                                        font.pixelSize: Appearance.font.pixelSize.normal
                                        color: modeItem.isSelected ? Appearance.m3colors.m3onPrimaryContainer : Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: modeItem.modelData.description
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: modeItem.isSelected ? Appearance.m3colors.m3onPrimaryContainer : Appearance.colors.colSubtext
                                        opacity: modeItem.isSelected ? 0.9 : 0.8
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Actions (Done)
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 16 * Appearance.effectiveScale
                spacing: 8 * Appearance.effectiveScale

                Item { Layout.fillWidth: true }

                RippleButton {
                    id: doneBtn
                    implicitHeight: 40 * Appearance.effectiveScale
                    leftPadding: 24 * Appearance.effectiveScale
                    rightPadding: 24 * Appearance.effectiveScale
                    buttonRadius: 20 * Appearance.effectiveScale
                    buttonText: I18nService.tr("Done")
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Qt.darker(Appearance.colors.colPrimary, 1.1)
                    colText: Appearance.colors.colOnPrimary
                    font.weight: Font.DemiBold
                    font.pixelSize: Appearance.font.pixelSize.small

                    onYChanged: if (root.navEngaged) Qt.callLater(() => root.syncNavRing())

                    onClicked: root.dismiss()
                }
            }
        }
    }
}
