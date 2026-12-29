pragma Singleton
pragma ComponentBehavior: Bound

import "functions" as Functions
import QtCore
import QtQuick
import Quickshell

Singleton {
    // XDG Dirs (with "file://")
    readonly property string home: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]
    readonly property string documents: StandardPaths.standardLocations(StandardPaths.DocumentsLocation)[0]
    readonly property string downloads: StandardPaths.standardLocations(StandardPaths.DownloadLocation)[0]
    readonly property string music: StandardPaths.standardLocations(StandardPaths.MusicLocation)[0]
    readonly property string pictures: StandardPaths.standardLocations(StandardPaths.PicturesLocation)[0]
    readonly property string videos: StandardPaths.standardLocations(StandardPaths.MoviesLocation)[0]
    readonly property string config: StandardPaths.standardLocations(StandardPaths.ConfigLocation)[0]
    readonly property string state: StandardPaths.standardLocations(StandardPaths.StateLocation)[0]
    readonly property string cache: StandardPaths.standardLocations(StandardPaths.CacheLocation)[0]
    readonly property string genericCache: Functions.FileUtils.trimFileProtocol(`${home}/.cache`)

    // NAnDoroid paths (without "file://")
    property string assetsPath: Quickshell.shellPath("assets")
    property string shellConfig: Functions.FileUtils.trimFileProtocol(`${home}/.config/nandoroid`)
    property string shellConfigName: "config.json"
    property string shellConfigPath: `${shellConfig}/${shellConfigName}`

    // Dynamic IPC prefixes targeting this running shell instance
    readonly property var ipcPrefix: ["qs", "-p", Quickshell.shellPath("shell.qml")]
    readonly property string ipcCommandPrefixString: `qs -p '${Quickshell.shellPath("shell.qml")}'`

    // Presets
    property string presetsPath: `${shellConfig}/presets`
    property string displayPresetsPath: `${shellConfig}/display-presets`
    property string presetsScriptPath: `${Quickshell.shellPath("scripts")}/presets.sh`

    // Matugen colors path
    property string generatedMaterialThemePath: Functions.FileUtils.trimFileProtocol(`${state}/user/generated/colors.json`)
    property string generatedLockColorsPath: Functions.FileUtils.trimFileProtocol(`${state}/user/generated/lockscreencolors.json`)

    // Notifications cache
    property string notificationsPath: Functions.FileUtils.trimFileProtocol(`${cache}/notifications/notifications.json`)

    // Favorites cache
    property string favoritesPathRaw: genericCache + "/nandoroid/favorites.json"
    property string favoritesPath: "file://" + favoritesPathRaw

    // Screenshots
    property string screenshotTemp: "/tmp/nandoroid/screenshots"
    property string screenshotDir: Functions.FileUtils.trimFileProtocol(`${pictures}/Screenshots`)

    // Ensure dirs and temp files exist (silences FileView warnings)
    Component.onCompleted: {
        const matugenFile = generatedMaterialThemePath;
        const matugenDir = matugenFile.substring(0, matugenFile.lastIndexOf('/'));
        const stateDir = Functions.FileUtils.trimFileProtocol(state);
        const genCache = genericCache;
        Quickshell.execDetached([
            "mkdir", "-p",
            `${shellConfig}`,
            `${presetsPath}`,
            `${displayPresetsPath}`,
            `${screenshotTemp}`,
            `${genCache}/nandoroid/thumbnails`,
            `${genCache}/nandoroid/coverArt`,
            `${genCache}/nandoroid/wallpaper_picker/search_thumbs`,
            `${genCache}/nandoroid/we_thumbs`,
            `${genCache}/matugen/hook_hashes`,
            `${genCache}/matugen/previews`,
            `${genCache}/matugen/lock`,
            matugenDir,
            `${stateDir}/quickshell`
        ])

        // Ensure GTK css files are writable regular files (not read-only symlinks)
        Quickshell.execDetached(["bash", "-c", "mkdir -p ~/.config/gtk-3.0 ~/.config/gtk-4.0 && for f in ~/.config/gtk-3.0/gtk.css ~/.config/gtk-4.0/gtk.css; do if [ -L \"$f\" ] || [ ! -w \"$f\" 2>/dev/null ]; then rm -f \"$f\" && touch \"$f\"; fi; done"])

        // Pre-create state files for FileView watchers
        Quickshell.execDetached(["touch", `${stateDir}/quickshell/nandoroid_states.json`, "/tmp/nandoroid_cava.conf"])
    }
}
