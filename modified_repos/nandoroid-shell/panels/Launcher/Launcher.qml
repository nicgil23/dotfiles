import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import "../../core"
import "../../services"

Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: panelWindow
        required property var modelData
        screen: modelData

        readonly property bool isActive: GlobalStates.activeScreen === modelData
        readonly property bool isOpen: GlobalStates.launcherOpen && isActive
        readonly property bool isPortrait: modelData.height > modelData.width

        visible: isOpen || (content && content.opacity > 0)

        // Fill the target screen with a transparent window to handle clicks outside
        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }

        WlrLayershell.namespace: "quickshell:launcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore

        HyprlandFocusGrab {
            id: grab
            windows: [panelWindow]
            active: isOpen
        }

        color: "transparent"

        onVisibleChanged: {
            if (visible && isActive) {
                LauncherSearch.query = "";
            }
        }

        // Close on click outside (on the window background)
        MouseArea {
            anchors.fill: parent
            onClicked: GlobalStates.launcherOpen = false
        }

        LauncherContent {
            id: content

            // Strictly bound to modelData dimensions so frame 0 slide-up works before Wayland maps the surface
            readonly property real _scale: Appearance.effectiveScale
            readonly property bool _showCategories: Config.ready && Config.options.search ? !!Config.options.search.enableGrouping : false
            readonly property real _chromeH: (24 + 40 + 16 + (_showCategories ? 52 : 0) + 24) * _scale
            readonly property real _cellH: (110 + 24) * _scale
            readonly property real maxAvailableW: Math.max(300, modelData.width - 24 * _scale)
            readonly property real maxAvailableH: Math.max(300, modelData.height - Appearance.sizes.statusBarHeightCurrent - 16 * _scale)
            readonly property real _targetH: Math.min(maxAvailableH, Math.round(modelData.height * (panelWindow.isPortrait ? 0.64 : 0.75)))
            readonly property int _visibleRows: Math.max(2, Math.floor((_targetH - _chromeH) / _cellH))

            width: Math.min(maxAvailableW, Math.ceil((9 * 100 + 48) * _scale))
            height: Math.min(maxAvailableH, Math.round(_chromeH + _visibleRows * _cellH))
            anchors.horizontalCenter: parent.horizontalCenter

            // Default state: below this screen
            y: modelData.height
            opacity: 0
            focus: panelWindow.isOpen

            states: [
                State {
                    name: "active"
                    when: panelWindow.isOpen
                    PropertyChanges {
                        target: content
                        // Pushed 2px below bottom edge to hide bottom border seamlessly
                        y: modelData.height - content.height + 2 * Appearance.effectiveScale
                        opacity: 1
                    }
                }
            ]

            transitions: [
                Transition {
                    from: ""
                    to: "active"
                    ParallelAnimation {
                        NumberAnimation {
                            target: content
                            property: "y"
                            duration: 250
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                        }
                        NumberAnimation {
                            target: content
                            property: "opacity"
                            duration: 200
                        }
                    }
                },
                Transition {
                    from: "active"
                    to: ""
                    ParallelAnimation {
                        NumberAnimation {
                            target: content
                            property: "y"
                            to: modelData.height
                            duration: 300
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasized
                        }
                        NumberAnimation {
                            target: content
                            property: "opacity"
                            to: 0
                            duration: 200
                        }
                    }
                }
            ]

            // Capture Escape key to close
            Keys.onEscapePressed: GlobalStates.launcherOpen = false
        }
    }
}
