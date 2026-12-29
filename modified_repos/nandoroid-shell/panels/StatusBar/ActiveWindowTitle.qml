import "../../core"
import "../../services"
import "../../widgets"
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Shows the active window's app class and title.
 * Class in subtext color, title below in main color. Both truncated with elide.
 */
Item {
    id: root
    property HyprlandMonitor monitor
    property color color: Appearance.colors.colStatusBarText
    property color subtextColor: Appearance.colors.colStatusBarSubtext
    
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel
    readonly property bool focusingThisMonitor: HyprlandData.activeWorkspace?.monitor == monitor?.name

    readonly property var monitorWindow: {
        const wsId = monitor?.activeWorkspace?.id ?? -1;
        if (wsId === -1) return null;
        const wsInfo = HyprlandData.workspaceById[wsId];
        if (wsInfo && wsInfo.lastwindow && wsInfo.lastwindow !== "0x0") {
            const last = HyprlandData.windowByAddress[wsInfo.lastwindow];
            if (last && last.mapped && !last.hidden && last.workspace?.id === wsId) return last;
        }
        const candidates = HyprlandData.hyprlandClientsForWorkspace(wsId).filter(w => w.mapped && !w.hidden);
        if (candidates.length === 0) return null;
        candidates.sort((a, b) => (a.focusHistoryID ?? 9999) - (b.focusHistoryID ?? 9999));
        return candidates[0];
    }

    property int textAlignment: Text.AlignLeft

    property string appClassText: root.focusingThisMonitor && root.activeWindow?.activated ?
                (root.activeWindow?.appId ?? I18nService.tr("Desktop")) : (root.monitorWindow?.class ?? I18nService.tr("Desktop"))

    property string appTitleText: root.focusingThisMonitor && root.activeWindow?.activated ?
                (root.activeWindow?.title ?? I18nService.tr("Overview")) : (root.monitorWindow?.title ?? ((monitor?.activeWorkspace?.id && monitor.activeWorkspace.id < 1000000) ? I18nService.tr("Workspace %1").replace("%1", monitor.activeWorkspace.id) : I18nService.tr("Desktop")))

    property real maxWidth: 400 * Appearance.effectiveScale

    implicitWidth: Math.min(Math.max(classText.implicitWidth, titleText.implicitWidth), root.maxWidth)
    implicitHeight: titleColumn.implicitHeight
    clip: true

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }

    ColumnLayout {
        id: titleColumn
        anchors.verticalCenter: parent.verticalCenter
        spacing: -2 * Appearance.effectiveScale
        width: root.width

        StyledText {
            id: classText
            Layout.fillWidth: true
            Layout.maximumWidth: root.maxWidth
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: root.subtextColor
            elide: Text.ElideRight
            horizontalAlignment: root.textAlignment
            text: root.appClassText
        }

        StyledText {
            id: titleText
            Layout.fillWidth: true
            Layout.maximumWidth: root.maxWidth
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.color
            elide: Text.ElideRight
            horizontalAlignment: root.textAlignment
            text: root.appTitleText
        }
    }
}
