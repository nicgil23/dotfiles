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
    readonly property bool isOpen: GlobalStates.quickSettingsOpen && isActive

    visible: isOpen || closeTimer.running

    exclusiveZone: 0
    WlrLayershell.namespace: "nandoroid:quick-settings"
    WlrLayershell.layer: isOpen || closeTimer.running ? WlrLayer.Overlay : WlrLayer.Background
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    color: "transparent"

    anchors.top: true
    anchors.right: true

    readonly property bool isCentered: GlobalStates.isCenteredStatusbar
    readonly property real centeredWidth: Config.ready && Config.options.statusBar
      ? Config.options.statusBar.centeredWidth * Appearance.effectiveScale : 1200
    readonly property real sidePadding: isCentered
      ? Math.round((modelData.width - Math.min(centeredWidth, modelData.width - 40 * Appearance.effectiveScale)) / 2)
      : 0

    // Floating QS inset (matching v1.6): 4px top + side gap
    readonly property real floatGap: 4 * Appearance.effectiveScale
    readonly property real topGap: panelWindow.floatGap

    margins.top: panelWindow.topGap
    margins.right: Math.min(panelWindow.sidePadding + (panelWindow.isCentered ? 0 : panelWindow.floatGap), Math.max(0, Math.round((modelData.width - implicitWidth) / 2)))
    implicitWidth: Math.min(Appearance.sizes.quickSettingsWidth, modelData.width - 16 * Appearance.effectiveScale)
    implicitHeight: modelData.height - panelWindow.topGap

    Timer { id: closeTimer; interval: 300 }

    onIsOpenChanged: {
      if (isOpen) {
        GlobalFocusGrab.addDismissable(panelWindow);
      } else {
        GlobalFocusGrab.removeDismissable(panelWindow);
        GlobalStates.quickSettingsEditMode = false;
        closeTimer.restart();
      }
    }

    Connections {
      target: GlobalFocusGrab
      function onDismissed() {
        GlobalStates.quickSettingsOpen = false;
        GlobalStates.quickSettingsEditMode = false;
      }
    }

    MouseArea {
      anchors.top: qsContent.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      onClicked: if (panelWindow.isOpen) GlobalFocusGrab.dismiss()
    }

    Item {
      id: qsContent
      property real _lastHeight: 500 * Appearance.effectiveScale
      width: panelWindow.width
      height: Math.min(panelWindow.height - 8 * Appearance.effectiveScale, qsLoader.item ? qsLoader.item.implicitHeight : _lastHeight)

      transform: Translate {
        id: qsSlide
        x: 0
        y: panelWindow.isOpen ? 0 : -qsContent.height - 40 * Appearance.effectiveScale
        Behavior on y {
          enabled: panelWindow.visible
          NumberAnimation { duration: 280; easing.bezierCurve: Appearance.animationCurves.standard }
        }
      }

      opacity: panelWindow.isOpen ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 280 } }

      Connections {
        target: qsLoader.item
        function onImplicitHeightChanged() {
          if (qsLoader.item && qsLoader.item.implicitHeight > 0) {
            qsContent._lastHeight = qsLoader.item.implicitHeight;
          }
        }
      }

      Loader {
        id: qsLoader
        anchors.fill: parent
        active: !(Config.ready && Config.options.system && Config.options.system.unloadInactivePanels) || panelWindow.visible
        asynchronous: false
        onLoaded: if (item && item.implicitHeight > 0) qsContent._lastHeight = item.implicitHeight
        sourceComponent: QuickSettingsContent {
          onClosed: {
            GlobalStates.quickSettingsOpen = false;
            GlobalStates.quickSettingsEditMode = false;
          }
        }
      }
    }
  }
}
