//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

/*
 * nandoroid-shell - Quickshell UI for Hyprland
 *
 * Original work Copyright (C) na-ive (https://github.com/na-ive/nandoroid-shell)
 * Derivative work / modifications Copyright (C) 2026 nicgil23
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <https://www.gnu.org/licenses/>.
 */


import "core"
import "services"
import "widgets"
import "panels/StatusBar"
import "panels/Dashboard"
import "panels/NotificationCenter"
import "panels/QuickSettings"
import "panels/QuickActions"
import "panels/WallpaperSelector"
import "panels/WallpaperPicker"
import "panels/Background"
import "panels/NotificationPopup"
import "panels/OSD"
import "panels/Alarm"
import "panels/Snackbar"
import "panels/Dialog"
import "panels/Lock"
import "panels/Session"
import "panels/Launcher"
import "panels/SystemMonitor"
import "panels/RegionSelector"
import "panels/ScreenCorners"
import "panels/Overview"
import "panels/Dock"
import "panels/Onboarding"
import "panels/FloatingLyrics"
import "panels/DatePicker"
import "panels/TimePicker"
import "panels/Settings"
import "panels/Settings/pages/Display"
import "panels/NetworkDialog"

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    // Reference singletons to ensure they are instantiated at startup
    readonly property var _caffeine: Caffeine
    readonly property var _versionService: VersionService
    readonly property var _idle: Idle
    readonly property var _displayService: DisplayService
    readonly property bool _unloadInactive: Config.ready && Config.options.system ? Config.options.system.unloadInactivePanels : true

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme()
        Wallpapers.syncSettings() // Ensure Wallpapers service is active and synced
        SmartAutomation.runAutomationCycle() // Kickstart smart automation
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (Config.ready) {
                if (!Config.options.system.onboardingCompleted) {
                    GlobalStates.onboardingOpen = true;
                }
                if (Config.options.workspaces && Config.options.workspaces.transitionStyle) {
                    HyprlandData.setWorkspaceTransition(Config.options.workspaces.transitionStyle);
                }
            }
        }
    }

    // ── Phase 0: Lock Screen ──
    Lock {}

    // ── Phase 1: Background ──
    Background {}
    DesktopWidgets {}
    Loader {
        active: Config.ready && Config.options.appearance && Config.options.appearance.lyrics
            ? Config.options.appearance.lyrics.showFloatingLyrics : false
        asynchronous: false
        sourceComponent: FloatingLyrics {}
    }

    // ── Phase 2: Status Bar ──
    StatusBar {}
    StatusBarTrayOverflow { id: trayOverflow }
    MediaNotchPopup {}
    DropzoneFloatingPopup {}

    // ── Phase 3: Popups ──
    NotificationPopup {}

    // ── Phase 4: Floating Panels (Dashboard, NotificationCenter, QuickSettings, QuickActions) ──
    NotificationCenterPanel {}
    QuickSettingsPanel {}
    DashboardPanel {}
    QuickActionsPanel {}

    // ── Phase 5: Popup closer (bridges closePopups signal to panel states) ──
    Connections {
        target: GlobalStates
        function onClosePopups() {
            GlobalStates.notificationCenterOpen = false;
            GlobalStates.quickSettingsOpen = false;
            GlobalStates.quickSettingsEditMode = false;
            GlobalStates.dashboardOpen = false;
            GlobalStates.quickActionsOpen = false;
        }
    }

    // ── Phase 6: Wallpaper Selector & Screen Decor ──
    Loader {
        active: root._unloadInactive ? GlobalStates.wallpaperSelectorOpen : true
        asynchronous: false
        sourceComponent: WallpaperSelector {}
    }
    Loader {
        active: root._unloadInactive ? GlobalStates.carouselWallpaperPickerOpen : true
        asynchronous: false
        sourceComponent: WallpaperPicker {}
    }
    ScreenCorners {}

    IpcHandler {
        target: "wallpaper"
        function openDesktop() {

            GlobalStates.wallpaperSelectorTarget = "desktop";
            GlobalStates.wallpaperSelectorOpen = true;
        }

        function openLock() {

            GlobalStates.wallpaperSelectorTarget = "lock";
            GlobalStates.wallpaperSelectorOpen = true;
        }

        function toggle() {
            GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen;
        }
    }

    IpcHandler {
        target: "wallpaper_picker"
        function open() { GlobalStates.carouselWallpaperPickerOpen = true }
        function close() { GlobalStates.carouselWallpaperPickerOpen = false }
        function toggle() { GlobalStates.carouselWallpaperPickerOpen = !GlobalStates.carouselWallpaperPickerOpen }
    }

    // ── Phase 7: OSD ──
    OSD {}

    // ── Phase 7.5: Alarm & Snackbar ──
    AlarmPanel {}
    SnackbarPanel {}

    // ── Phase 8: Session Menu ──
    Loader {
        active: root._unloadInactive ? GlobalStates.sessionOpen : true
        asynchronous: false
        sourceComponent: SessionPanel {}
    }

    // ── Phase 8.5: Dock ──
    Dock {}

    // ── Phase 9: Launcher & Overview ──
    // Launchers stay always-loaded (exempt from memory saver): LauncherSearch
    // seeds GlobalStates.initialSpotlightQuery for prefix shortcuts.
    Launcher {}
    Loader {
        active: root._unloadInactive ? GlobalStates.overviewOpen : true
        asynchronous: false
        sourceComponent: OverviewPopup {}
    }

    SpotlightLauncher {}

    // ── Phase 10: Settings & Display Identify Overlay ──
    Loader {
        active: root._unloadInactive ? GlobalStates.settingsOpen : true
        asynchronous: false
        sourceComponent: Settings {}
    }
    Loader {
        active: DisplayService.identifying
        asynchronous: false
        sourceComponent: DisplayIdentifyOverlay {}
    }

    IpcHandler {
        target: "display"
        function identify() { DisplayService.identifyMonitors() }
        function refresh() { DisplayService.refreshAll() }
        function applyPreset(name: string) { DisplayService.applyPreset(name, false) }
        function openSettings() {
            GlobalStates.settingsPageIndex = 3
            GlobalStates.activateSettings()
        }
    }


    // ── Phase 12: System Monitor & Onboarding ──
    Loader {
        active: GlobalStates.systemMonitorOpen
        asynchronous: false
        sourceComponent: SystemMonitorPanel {}
    }
    Loader {
        active: GlobalStates.onboardingOpen
        asynchronous: false
        sourceComponent: OnboardingPanel {}
    }

    // ── Phase 13: Date / Time Pickers (Polkit handled by polkit-kde-authentication-agent-1) ──
    DialogPanel {}
    DatePickerPanel {}
    TimePickerPanel {}
    Loader {
        active: GlobalStates.addNetworkDialogOpen
        asynchronous: false
        sourceComponent: AddNetworkPanel {}
    }
    Loader {
        active: GlobalStates.networkPasswordDialogOpen
        asynchronous: false
        sourceComponent: NetworkPasswordPanel {}
    }

    IpcHandler {
        target: "launcher"
        function open() { GlobalStates.launcherOpen = true }
        function close() { GlobalStates.launcherOpen = false }
        function toggle() { GlobalStates.launcherOpen = !GlobalStates.launcherOpen }
    }

    IpcHandler {
        target: "spotlight"
        function open() { 
            GlobalStates.initialSpotlightQuery = ""; 
            GlobalStates.spotlightOpen = true 
        }
        function close() { GlobalStates.spotlightOpen = false }
        function toggle() { 
            GlobalStates.initialSpotlightQuery = ""; 
            GlobalStates.spotlightOpen = !GlobalStates.spotlightOpen 
        }

        function browse_avatar() {
            avatarPickerProc.running = true;
        }
    }

    Process {
        id: avatarPickerProc
        command: ["zenity", "--file-selection", "--title=Select Avatar", "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.svg", "--modal"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = this.text.trim();
                if (path !== "") {
                    Config.options.bar.avatar_path = path;
                    Config.options.profile.avatarPicture = path;
                }
            }
        }
    }

    Connections {
        target: Wallpapers
        function onPickerFinished() {
            GlobalStates.wallpaperSelectorOpen = true;
        }
    }

    IpcHandler {
        target: "settings"
        function open() { GlobalStates.activateSettings() }
        function open_direct() { GlobalStates.settingsOpen = true }
        function close() { GlobalStates.settingsOpen = false }
        function toggle() { GlobalStates.activateSettings() }
    }

    IpcHandler {
        target: "notifications"
        function open() { GlobalStates.notificationCenterOpen = true }
        function close() { GlobalStates.notificationCenterOpen = false }
        function toggle() { GlobalStates.notificationCenterOpen = !GlobalStates.notificationCenterOpen }
    }

    IpcHandler {
        target: "quicksettings"
        function open() { GlobalStates.quickSettingsOpen = true }
        function close() { GlobalStates.quickSettingsOpen = false }
        function toggle() { GlobalStates.quickSettingsOpen = !GlobalStates.quickSettingsOpen }
    }

    IpcHandler {
        target: "quickactions"
        function open() { GlobalStates.quickActionsOpen = true }
        function close() { GlobalStates.quickActionsOpen = false }
        function toggle() { GlobalStates.quickActionsOpen = !GlobalStates.quickActionsOpen }
    }

    GlobalShortcut {
        name: "quickActions"
        description: "Toggles the quick actions panel"
        onPressed: GlobalStates.quickActionsOpen = !GlobalStates.quickActionsOpen
    }

    IpcHandler {
        target: "overview"
        function open() { GlobalStates.overviewOpen = true }
        function close() { GlobalStates.overviewOpen = false }
        function toggle() { GlobalStates.overviewOpen = !GlobalStates.overviewOpen }
    }

    IpcHandler {
        target: "dashboard"
        function open() { GlobalStates.dashboardOpen = true }
        function close() { GlobalStates.dashboardOpen = false }
        function toggle() { GlobalStates.dashboardOpen = !GlobalStates.dashboardOpen }
    }

    // ==========================================
    // Native Wayland Global Shortcuts
    // ==========================================
    GlobalShortcut {
        name: "wallpaperSelector"
        description: "Toggle Wallpaper Selector"
        onPressed: {
            GlobalStates.wallpaperSelectorTarget = "desktop"
            GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen
        }
    }

    GlobalShortcut {
        name: "carouselWallpaperPicker"
        description: "Toggle Carousel Wallpaper Picker"
        onPressed: {
            GlobalStates.carouselWallpaperPickerOpen = !GlobalStates.carouselWallpaperPickerOpen
        }
    }

    GlobalShortcut {
        name: "wallpaperRandomFavorite"
        description: "Set a random favorite wallpaper"
        onPressed: Wallpapers.selectRandomFavorite()
    }

    GlobalShortcut {
        name: "settings"
        description: "Toggle Settings Panel"
        onPressed: GlobalStates.activateSettings()
    }

    GlobalShortcut {
        name: "spotlightEmoji"
        description: "Open Spotlight in Emoji mode"
        onPressed: {
            GlobalStates.initialSpotlightQuery = ":"
            GlobalStates.spotlightOpen = true
        }
    }

    GlobalShortcut {
        name: "spotlightFiles"
        description: "Open Spotlight in File search mode"
        onPressed: {
            GlobalStates.initialSpotlightQuery = "/"
            GlobalStates.spotlightOpen = true
        }
    }

    GlobalShortcut {
        name: "spotlightCommand"
        description: "Open Spotlight in Command mode"
        onPressed: {
            GlobalStates.initialSpotlightQuery = ">"
            GlobalStates.spotlightOpen = true
        }
    }

    GlobalShortcut {
        name: "spotlightTools"
        description: "Open Spotlight in Tools mode"
        onPressed: {
            GlobalStates.initialSpotlightQuery = "."
            GlobalStates.spotlightOpen = true
        }
    }

    GlobalShortcut {
        name: "spotlightClipboard"
        description: "Open Spotlight in Clipboard mode"
        onPressed: {
            GlobalStates.initialSpotlightQuery = ";"
            GlobalStates.spotlightOpen = true
        }
    }

    GlobalShortcut {
        name: "dropzoneToggle"
        description: "Toggle Dropzone Floating Island"
        onPressed: {
            GlobalStates.dropzoneNotchOpen = !GlobalStates.dropzoneNotchOpen
        }
    }

    IpcHandler {
        target: "session"
        function open() { GlobalStates.sessionOpen = true }
        function close() { GlobalStates.sessionOpen = false }
        function toggle() { GlobalStates.sessionOpen = !GlobalStates.sessionOpen }
    }

    IpcHandler {
        target: "pomodoro"
        function start() { PomodoroService.start() }
        function pause() { PomodoroService.pause() }
        function stop() { PomodoroService.stop() }
        function reset() { 
            PomodoroService.reset();
            PomodoroService.rotations = 0;
        }
    }

    IpcHandler {
        target: "systemmonitor"
        function open() { GlobalStates.activateSystemMonitor() }
        function open_direct() { GlobalStates.systemMonitorOpen = true }
        function close() { GlobalStates.systemMonitorOpen = false }
        function toggle() { GlobalStates.activateSystemMonitor() }
    }

    IpcHandler {
        target: "dropzone"
        function add(pathsStr: string) {
            if (!pathsStr) return
            let list = pathsStr.split(/[\r\n]+/).filter(p => p.trim().length > 0)
            DropzoneService.addFiles(list)
        }
        function open() { GlobalStates.dropzoneNotchOpen = true }
        function close() { GlobalStates.dropzoneNotchOpen = false }
        function toggle() { GlobalStates.dropzoneNotchOpen = !GlobalStates.dropzoneNotchOpen }
        function clear() { DropzoneService.clearAll() }
    }

    // ── Phase 14: Region Selector ──
    RegionSelector { id: regionSelector }
    Loader {
        active: ScreenRecord.active && ScreenRecord.geometry !== "" && ScreenRecord.geometry !== "fullscreen"
        asynchronous: false
        sourceComponent: RecordingMarker {}
    }

    GlobalShortcut {
        name: "regionScreenshot"
        description: "Takes a screenshot of the selected region"
        onPressed: regionSelector.screenshot()
    }
    GlobalShortcut {
        name: "regionSearch"
        description: "Searches the selected region"
        onPressed: regionSelector.search()
    }
    GlobalShortcut {
        name: "regionOcr"
        description: "Recognizes text in the selected region"
        onPressed: regionSelector.ocr()
    }
    GlobalShortcut {
        name: "regionRecord"
        description: "Records the selected region"
        onPressed: regionSelector.record()
    }
    GlobalShortcut {
        name: "regionRecordWithSound"
        description: "Records the selected region with sound"
        onPressed: regionSelector.recordWithSound()
    }
    GlobalShortcut {
        name: "regionQRCode"
        description: "Scans a QR code in the selected region"
        onPressed: regionSelector.qrcode()
    }

    // ── Phase 15: Screenshot Overlay ──
    Loader {
        active: GlobalStates.accentPickerOpen
        asynchronous: false
        sourceComponent: AccentPicker {}
    }

    Variants {
        model: Quickshell.screens
        
        Loader {
            id: screenshotOverlayLoader
            required property var modelData
            property string pendingPath: ""
            property bool _hadImage: false
            active: false
            sourceComponent: ScreenshotOverlay {
                targetScreen: screenshotOverlayLoader.modelData
            }
            onLoaded: {
                if (pendingPath !== "" && item) {
                    _hadImage = true;
                    item.imagePath = pendingPath;
                    pendingPath = "";
                }
            }

            Connections {
                target: screenshotOverlayLoader.item
                ignoreUnknownSignals: true
                function onVisibleChanged() {
                    if (screenshotOverlayLoader.item && !screenshotOverlayLoader.item.visible && screenshotOverlayLoader._hadImage) {
                        screenshotOverlayLoader._hadImage = false;
                        screenshotOverlayLoader.pendingPath = "";
                        screenshotOverlayLoader.active = false;
                    }
                }
            }

            Connections {
                target: GlobalStates
                function onScreenshotTaken(path) {
                    if (Config.options.screenshot.showPreview && screenshotOverlayLoader.modelData === (GlobalStates.activeScreen ?? Quickshell.screens[0])) {
                        if (screenshotOverlayLoader.active && screenshotOverlayLoader.item) {
                            screenshotOverlayLoader._hadImage = true;
                            screenshotOverlayLoader.item.imagePath = path;
                        } else {
                            screenshotOverlayLoader.pendingPath = path;
                            screenshotOverlayLoader.active = true;
                        }
                    }
                }
            }
        }
    }
}
