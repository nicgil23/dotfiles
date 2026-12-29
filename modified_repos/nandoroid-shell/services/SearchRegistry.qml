pragma Singleton

/**
 * ╔════════════ SEARCH INDEX REGISTRY ════════════╗
 * ║                                               ║
 * ║ IMPORTANT: When adding new settings pages or  ║
 * ║ sub-components, you MUST register the .qml    ║
 * ║ file path in the settingsFiles list below     ║
 * ║ to make it searchable.                        ║
 * ║                                               ║
 * ╚═══════════════════════════════════════════════╝
 */

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "."

Item {
    id: root

    property string currentSearch: ""
    property var sections: []
    property var _buildSections: []
    property bool isIndexing: pageFile.currentIndex < pageFile.files.length && pageFile.files.length > 0
    property var pendingJump: null

    readonly property int _indexVersion: 4
    readonly property string _indexCachePath: Directories.genericCache + "/nandoroid/search_index.json"

    readonly property var settingsFiles: [
        { file: "panels/Settings/pages/Network/NetworkSettings.qml", pageIndex: 0 },
        { file: "panels/Settings/pages/Network/NetworkMainView.qml", pageIndex: 0 },
        { file: "panels/Settings/pages/Network/NetworkSavedView.qml", pageIndex: 0 },
        { file: "panels/Settings/pages/Network/NetworkWiredView.qml", pageIndex: 0 },
        { file: "panels/Settings/pages/Bluetooth/BluetoothSettings.qml", pageIndex: 1 },
        { file: "panels/Settings/pages/Audio/AudioSettings.qml", pageIndex: 2 },
        { file: "panels/Settings/pages/Audio/SysSounds.qml", pageIndex: 2 },
        { file: "panels/Settings/pages/Display/DisplaySettings.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/Display/DisplayCanvas.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/Display/DisplayMonitorConfig.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/Display/DisplayWorkspaces.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/Display/DisplayPresets.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/Display/DisplayEyeCare.qml", pageIndex: 3 },
        { file: "panels/Settings/pages/WallpaperStyle/WsWallpaperCycle.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsWallpaperTransition.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WallpaperStyleSettings.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsThemeColor.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsLauncher.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsDock.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsOverview.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsCava.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsLockscreen.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsOverlay.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsStatusBar.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsScreenDecor.qml", pageIndex: 4 },
        { file: "panels/Settings/pages/WallpaperStyle/WsTypography.qml", pageIndex: 4 },
        // Widgets Page components (pageIndex: 5)
        { file: "panels/Settings/pages/Widgets/WidgetsSettings.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/WallpaperStyle/WsClock.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsAtAGlance.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsDesktopMedia.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsSystemMonitor.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsWeather.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsCurrency.qml", pageIndex: 5 },
        { file: "panels/Settings/pages/Widgets/WsGithub.qml", pageIndex: 5 },
        // System Page components (pageIndex: 6)
        { file: "panels/Settings/pages/System/SystemSettings.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysDateTime.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysLanguage.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysScreenshot.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysPerformance.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysGameMode.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysPower.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysDisk.qml", pageIndex: 6 },
        { file: "panels/Settings/pages/System/SysSystemInterface.qml", pageIndex: 6 },
        // Services Page components (pageIndex: 7)
        { file: "panels/Settings/pages/Services/ServicesSettings.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesWeather.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesSearch.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesNetwork.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesMedia.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesLyrics.qml", pageIndex: 7 },
        { file: "panels/Settings/pages/Services/ServicesGitHub.qml", pageIndex: 7 },
        // About Page components (pageIndex: 8)
        { file: "panels/Settings/pages/About/AboutSettings.qml", pageIndex: 8 },
        { file: "panels/Settings/pages/About/AboutMainView.qml", pageIndex: 8 },
        { file: "panels/Settings/pages/About/AboutUpdate.qml", pageIndex: 8 },
        { file: "panels/Settings/pages/About/AboutDependency.qml", pageIndex: 8 },
        { file: "panels/Settings/pages/About/AboutCredits.qml", pageIndex: 8 },
        // Profile Page components (pageIndex: 9)
        { file: "panels/Settings/pages/Profile/ProfileSettings.qml", pageIndex: 9 },
        { file: "panels/Settings/pages/Profile/PrAvatar.qml", pageIndex: 9 },
        { file: "panels/Settings/pages/Profile/PrIdentity.qml", pageIndex: 9 },
        { file: "panels/Settings/pages/Profile/PrPresets.qml", pageIndex: 9 }
    ]

    function ensureIndexed() {
        if (root.sections.length === 0 && !root.isIndexing) {
            root.startIndexing();
        }
    }

    function startIndexing() {
        _buildSections = [];
        pageFile.startIndex(root.settingsFiles);
    }

    function _saveIndexCache(builtSections) {
        const payload = JSON.stringify({
            version: root._indexVersion,
            fileCount: root.settingsFiles.length,
            sections: builtSections
        });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._indexCachePath
        ]);
    }

    FileView {
        id: indexCacheFile
        path: "file://" + root._indexCachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && parsed.version === root._indexVersion && parsed.fileCount === root.settingsFiles.length && Array.isArray(parsed.sections)) {
                    root.sections = parsed.sections;
                }
            } catch (e) {}
        }
    }

    FileView {
        id: pageFile
        property var files: []
        property int currentIndex: 0

        function startIndex(filesArray) {
            files = filesArray;
            currentIndex = 0;
            loadNext();
        }

        function _advance() {
            currentIndex++;
            if (currentIndex < files.length) {
                Qt.callLater(() => loadNext());
            } else {
                // Single assignment (avoids O(N^2) array copying during indexing)
                root.sections = root._buildSections;
                root._saveIndexCache(root._buildSections);
            }
        }

        function loadNext() {
            if (currentIndex >= files.length) return;
            path = Quickshell.shellPath(files[currentIndex].file);
            reload();
        }

        onLoaded: {
            const content = text();
            if (content) {
                root.indexQmlFile(content, files[currentIndex].pageIndex);
            }
            _advance();
        }

        onLoadFailed: (error) => {
            console.error("[SearchRegistry] Failed to load file:", path, "Error:", error);
            _advance();
        }
    }

    function indexQmlFile(qmlText, pageIndex) {
        if (!qmlText) return;

        // 1. Find all SearchHandlers to identify "Portals"
        let handlerRegex = /SearchHandler\s*\{[\s\S]*?searchString\s*:\s*["']([^"']+)["'](?:[\s\S]*?aliases\s*:\s*\[([\s\S]*?)\])?/g;
        let handlerMatch;
        let portals = [];
        while ((handlerMatch = handlerRegex.exec(qmlText)) !== null) {
            let canonical = handlerMatch[1];
            let aliasStr = handlerMatch[2] || "";
            let aliases = aliasStr.split(",").map(s => s.replace(/["']/g, "").trim()).filter(s => s !== "");
            portals.push({ canonical: canonical, aliases: aliases });
        }

        // 2. Fallback to page title if no portals found
        if (portals.length === 0) {
            portals.push({ canonical: getPageName(pageIndex), aliases: [] });
        }

        // 3. Find all searchable strings
        let propRegex = /(?:title|text|buttonText|placeholderText|mainText|label|name|description|hint|headerText)\s*:\s*(?:(?:qsTr|qsTranslate)\s*\(\s*)?["']([^"']+)["']/g;
        let propMatch;
        let allStrings = [];
        while ((propMatch = propRegex.exec(qmlText)) !== null) {
            let str = propMatch[1];
            if (str.length >= 2 && !allStrings.includes(str)) allStrings.push(str);
        }

        portals.forEach(portal => {
            registerSection({
                pageIndex: pageIndex,
                title: getPageName(pageIndex),
                canonical: portal.canonical,
                aliases: portal.aliases,
                contentStrings: allStrings
            });
        });
    }

    function getPageName(index) {
        const names = ["Network", "Bluetooth", "Audio", "Display", "Customize", "Widgets", "System", "Services", "About", "Profile"];
        return names[index] || "Unknown";
    }

    function registerSection(data) {
        let tokens = new Set();
        tokenize(data.canonical).forEach(t => tokens.add(t));
        data.aliases.forEach(a => tokenize(a).forEach(t => tokens.add(t)));
        data.contentStrings.forEach(s => tokenize(s).forEach(t => tokens.add(t)));

        data.tokens = Array.from(tokens);
        data.translatedTitle = qsTr(data.title);
        data.canonicalLower = data.canonical.toLowerCase();
        data.aliasesLower = data.aliases.map(a => a.toLowerCase());
        _buildSections.push(data);
    }

    function tokenize(text) {
        if (!text) return [];
        return text.toLowerCase().split(/[^a-z0-9_]+/).filter(t => t.length >= 2);
    }

    function levenshtein(a, b) {
        if (a.length === 0) return b.length;
        if (b.length === 0) return a.length;
        let matrix = [];
        for (let i = 0; i <= b.length; i++) matrix[i] = [i];
        for (let j = 0; j <= a.length; j++) matrix[0][j] = j;
        for (let i = 1; i <= b.length; i++) {
            for (let j = 1; j <= a.length; j++) {
                if (b.charAt(i - 1) === a.charAt(j - 1)) matrix[i][j] = matrix[i - 1][j - 1];
                else matrix[i][j] = Math.min(matrix[i - 1][j - 1] + 1, matrix[i][j - 1] + 1, matrix[i - 1][j] + 1);
            }
        }
        return matrix[b.length][a.length];
    }

    function getResultsRanked(query) {
        if (!query || query.trim() === "") return [];
        if (sections.length === 0) {
            ensureIndexed();
            return [];
        }
        query = query.toLowerCase().trim();
        let queryTokens = tokenize(query);

        let results = [];
        for (let section of sections) {
            let score = 0;
            const canonLow = section.canonicalLower || section.canonical.toLowerCase();
            const aliasesLow = section.aliasesLower || section.aliases.map(a => a.toLowerCase());

            if (canonLow === query) score += 10000;
            else if (canonLow.includes(query)) score += 5000;

            for (let i = 0; i < aliasesLow.length; i++) {
                const aLow = aliasesLow[i];
                if (aLow === query) score += 8000;
                else if (aLow.includes(query)) score += 4000;
            }

            for (let qToken of queryTokens) {
                for (let sToken of section.tokens) {
                    if (sToken === qToken) score += 1000;
                    else if (sToken.includes(qToken)) score += 200;
                }
            }

            if (score > 0) {
                results.push({
                    pageIndex: section.pageIndex,
                    title: section.translatedTitle,
                    matchedString: section.canonical,
                    score: score
                });
            }
        }

        results.sort((a, b) => b.score - a.score);

        let uniqueResults = [];
        let seenTargets = new Set();
        for (let res of results) {
            let key = res.pageIndex + "|" + res.matchedString.toLowerCase();
            if (!seenTargets.has(key)) {
                uniqueResults.push(res);
                seenTargets.add(key);
            }
        }

        return uniqueResults;
    }

    function getBestResult(query) {
        let results = getResultsRanked(query);
        return results.length > 0 ? results[0] : null;
    }

    function getAllResults() {
        if (sections.length === 0) {
            ensureIndexed();
            return [];
        }
        let uniqueResults = [];
        let seenTargets = new Set();
        for (let section of sections) {
            let key = section.pageIndex + "|" + section.canonical.toLowerCase();
            if (!seenTargets.has(key)) {
                uniqueResults.push({
                    pageIndex: section.pageIndex,
                    title: section.translatedTitle,
                    matchedString: section.canonical
                });
                seenTargets.add(key);
            }
        }
        uniqueResults.sort((a, b) => {
            if (a.pageIndex !== b.pageIndex) return a.pageIndex - b.pageIndex;
            return a.title.localeCompare(b.title);
        });
        return uniqueResults;
    }
}
