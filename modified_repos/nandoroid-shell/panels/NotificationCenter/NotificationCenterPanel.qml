import "../../core"
import "../../services"
import "../../widgets"
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Variants {
  model: Quickshell.screens

  PanelWindow {
    id: panelWindow
    required property var modelData
    screen: modelData

    readonly property bool isActive: GlobalStates.activeScreen === modelData
    readonly property bool isOpen: GlobalStates.notificationCenterOpen && isActive

    visible: isOpen || closeTimer.running

    exclusiveZone: 0
    WlrLayershell.namespace: "nandoroid:notification-center"
    WlrLayershell.layer: isOpen || closeTimer.running ? WlrLayer.Overlay : WlrLayer.Background
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    color: "transparent"

    anchors.top: true
    anchors.left: true

    readonly property bool isCentered: GlobalStates.isCenteredStatusbar
    readonly property real centeredWidth: Config.ready && Config.options.statusBar
      ? Config.options.statusBar.centeredWidth * Appearance.effectiveScale : 1200
    readonly property real sidePadding: isCentered
      ? Math.round((modelData.width - Math.min(centeredWidth, modelData.width - 40 * Appearance.effectiveScale)) / 2)
      : 0

    margins.left: Math.min(panelWindow.sidePadding, Math.max(0, Math.round((modelData.width - implicitWidth) / 2)))
    implicitWidth: Math.min(Appearance.sizes.notificationCenterWidth, modelData.width - 16 * Appearance.effectiveScale)
    implicitHeight: Math.round(modelData.height * 0.85)

    Timer { id: closeTimer; interval: 300 }

    onIsOpenChanged: {
      if (isOpen) {
        GlobalFocusGrab.addDismissable(panelWindow);
      } else {
        GlobalFocusGrab.removeDismissable(panelWindow);
        closeTimer.restart();
      }
    }

    Connections {
      target: GlobalFocusGrab
      function onDismissed() {
        GlobalStates.notificationCenterOpen = false;
      }
    }

    MouseArea {
      anchors.top: ncContent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      onClicked: if (panelWindow.isOpen) GlobalFocusGrab.dismiss()
    }

    Item {
      id: ncContent
      property real _lastHeight: 400 * Appearance.effectiveScale
      width: panelWindow.width
      implicitHeight: ncLoader.item ? ncLoader.item.implicitHeight : _lastHeight
      height: Math.min(panelWindow.height, ncContent.implicitHeight)

      Behavior on height {
        enabled: panelWindow.visible
        NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
      }

      transform: Translate {
        id: ncSlide
        x: panelWindow.isOpen ? 0 : (panelWindow.isCentered ? 0 : -ncContent.width - 40 * Appearance.effectiveScale)
        y: panelWindow.isOpen ? 0 : (panelWindow.isCentered ? -ncContent.height - 40 * Appearance.effectiveScale : 0)
        Behavior on x {
          enabled: panelWindow.visible
          NumberAnimation { duration: 280; easing.bezierCurve: Appearance.animationCurves.standard }
        }
        Behavior on y {
          enabled: panelWindow.visible
          NumberAnimation { duration: 280; easing.bezierCurve: Appearance.animationCurves.standard }
        }
      }

      opacity: panelWindow.isOpen ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 280 } }

      Connections {
        target: ncLoader.item
        function onImplicitHeightChanged() {
          if (ncLoader.item && ncLoader.item.implicitHeight > 0) {
            ncContent._lastHeight = ncLoader.item.implicitHeight;
          }
        }
      }

      Loader {
        id: ncLoader
        anchors.fill: parent
        active: !(Config.ready && Config.options.system && Config.options.system.unloadInactivePanels) || panelWindow.visible
        asynchronous: false
        onLoaded: if (item && item.implicitHeight > 0) ncContent._lastHeight = item.implicitHeight
        sourceComponent: NotificationCenterContent {
          onClosed: GlobalStates.notificationCenterOpen = false
        }
      }
    }
  }
}
