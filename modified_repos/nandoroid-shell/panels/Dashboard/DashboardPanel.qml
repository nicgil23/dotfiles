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
    readonly property bool isOpen: GlobalStates.dashboardOpen && isActive

    visible: isOpen || closeTimer.running

    exclusiveZone: 0
    WlrLayershell.namespace: "nandoroid:dashboard"
    WlrLayershell.layer: isOpen || closeTimer.running ? WlrLayer.Overlay : WlrLayer.Background
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    color: "transparent"

    anchors.top: true
    anchors.left: true

    readonly property bool _unloadInactive: Config.ready && Config.options.system ? Config.options.system.unloadInactivePanels : true
    readonly property int shoulderRadius: (Config.ready && Config.options.statusBar && (Config.options.statusBar.roundedCorners ?? true))
      ? Appearance.rounding.screenRounding : 0
    readonly property real maxPanelW: Math.max(320, modelData.width - 16 * Appearance.effectiveScale)
    readonly property real dashWidth: Math.min(maxPanelW, dashLoader.item ? dashLoader.item.implicitWidth : (Appearance.sizes.dashboardWidth + 2 * shoulderRadius))
    readonly property real dashHeight: Math.min(modelData.height - Appearance.sizes.statusBarHeightCurrent - 20 * Appearance.effectiveScale, Appearance.sizes.dashboardHeight)
    readonly property real centeredX: Math.max(0, Math.round((modelData.width - panelWindow.dashWidth) / 2))

    margins.top: (dashLoader.item && dashLoader.item.showShoulders) ? -1 : 4 * Appearance.effectiveScale
    margins.left: panelWindow.centeredX
    implicitWidth: panelWindow.dashWidth
    implicitHeight: panelWindow.dashHeight

    Timer { id: closeTimer; interval: 400 }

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
        GlobalStates.dashboardOpen = false;
      }
    }

    Loader {
      id: dashLoader
      anchors.fill: parent
      active: !panelWindow._unloadInactive || panelWindow.visible
      asynchronous: false
      sourceComponent: DashboardContent {
        onClosed: GlobalStates.dashboardOpen = false
      }
    }
  }
}
