pragma Singleton
pragma ComponentBehavior: Bound

import "../core"
import "../core/functions" as Functions
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Watches Matugen-generated colors.json and applies M3 color tokens to Appearance.m3colors.
 * Call reapplyTheme() on startup since Singletons are lazily loaded.
 */
Singleton {
    id: root
    
    readonly property string generatedPath: Directories.generatedMaterialThemePath
    readonly property string themesDir: "file://" + Directories.assetsPath + "/themes/"
    
    property string filePath: {
        if (!Config.ready) return generatedPath;
        const bg = Config.options.appearance.background;
        if (bg.matugen || bg.matugenThemeFile === "") return generatedPath;
        return themesDir + bg.matugenThemeFile;
    }

    property string _lastAppliedDesktop: ""
    property string _lastAppliedLock: ""

    function _parseToM3Map(fileContent) {
        const json = JSON.parse(fileContent)
        const mapped = {}
        for (const key in json) {
            if (json.hasOwnProperty(key)) {
                const camelCaseKey = key.replace(/_([a-z])/g, (g) => g[1].toUpperCase())
                mapped[`m3${camelCaseKey}`] = json[key]
            }
        }
        return mapped
    }

    function _applyMappedObj(targetObj, mapped) {
        for (const m3Key in mapped) {
            if (targetObj.hasOwnProperty(m3Key)) {
                targetObj[m3Key] = mapped[m3Key]
            }
        }
        targetObj.darkmode = Functions.ColorUtils.isDark(targetObj.m3background)
    }

    function reapplyTheme() {
        root._lastAppliedDesktop = ""
        themeFileView.reload()
    }

    function applyColors(fileContent) {
        if (!fileContent || fileContent === root._lastAppliedDesktop) return
        const mapped = root._parseToM3Map(fileContent)
        root._applyMappedObj(Appearance.m3colors, mapped)
        root._lastAppliedDesktop = fileContent

        // Mirror to lockscreen palette when not using a separate lockscreen wallpaper
        if (Config.ready && !Config.options.lock.useSeparateWallpaper) {
            root._applyMappedObj(Appearance.lockM3colors, mapped)
            root._lastAppliedLock = fileContent
        }
    }

    function applyLockColors(fileContent) {
        if (!fileContent || fileContent === root._lastAppliedLock) return
        const mapped = root._parseToM3Map(fileContent)
        root._applyMappedObj(Appearance.lockM3colors, mapped)
        root._lastAppliedLock = fileContent
    }

    FileView {
        id: themeFileView
        path: Qt.resolvedUrl(root.filePath)
        watchChanges: true
        onFileChanged: {
            this.reload()
        }
        onLoaded: {
            const fileContent = themeFileView.text()
            if (fileContent.trim() !== "") {
                try {
                    root.applyColors(fileContent)
                } catch (e) {
                    console.warn("[MaterialThemeLoader] parse error:", e)
                }
            }
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                Wallpapers.initializeMatugen()
            }
        }
    }
}
