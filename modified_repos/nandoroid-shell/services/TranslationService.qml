pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../core/functions" as Functions

/**
 * TranslationService.qml
 * Handles text translation using 'translate-shell' (trans) with:
 * - Persistent 30d cache for available language codes (~/.cache/nandoroid/trans_langs.json)
 * - In-memory LRU cache (50 entries) for recent translations
 */
Singleton {
    id: root

    property string translatedText: ""
    property bool isTranslating: translateProc.running
    property var availableLanguages: ["auto", "en", "id", "ja", "zh", "ko", "fr", "de", "es", "it", "ru", "pt"]

    readonly property string _langsCachePath: Directories.genericCache + "/nandoroid/trans_langs.json"
    readonly property real _langsTtlMs: 30 * 24 * 60 * 60 * 1000
    readonly property int _maxTransEntries: 50

    property var _transCache: ({})
    property var _transOrder: []
    property string _pendingKey: ""

    function _storeTranslation(key, value) {
        if (!key) return;
        const idx = _transOrder.indexOf(key);
        if (idx !== -1) _transOrder.splice(idx, 1);
        _transOrder.push(key);
        _transCache[key] = value;
        while (_transOrder.length > _maxTransEntries) {
            const oldest = _transOrder.shift();
            delete _transCache[oldest];
        }
    }

    function _saveLangsCache(langs) {
        const payload = JSON.stringify({ fetchedAt: Date.now(), languages: langs });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._langsCachePath
        ]);
    }

    function translate(text, source, target) {
        const cleanText = (text || "").trim();
        if (cleanText.length === 0) {
            root.translatedText = "";
            return;
        }

        const s = source || "auto";
        const t = target || "en";
        const key = `${s}|${t}|${cleanText}`;

        if (_transCache[key] !== undefined) {
            if (translateProc.running) translateProc.terminate();
            root.translatedText = _transCache[key];
            return;
        }

        if (translateProc.running) translateProc.terminate();

        const cmd = `trans -brief`
            + ` -s '${Functions.StringUtils.shellSingleQuoteEscape(s)}'`
            + ` -t '${Functions.StringUtils.shellSingleQuoteEscape(t)}'`
            + ` '${Functions.StringUtils.shellSingleQuoteEscape(cleanText)}'`;

        root._pendingKey = key;
        translateProc.command = ["bash", "-c", cmd];
        translateProc.buffer = "";
        translateProc.running = true;
    }

    Process {
        id: translateProc
        command: []
        running: false
        property string buffer: ""
        stdout: SplitParser {
            onRead: data => {
                translateProc.buffer += data;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (this.text.trim().length > 0) {
                    console.error("[TranslationService] stderr:", this.text.trim());
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                const res = translateProc.buffer.trim();
                root.translatedText = res;
                if (root._pendingKey !== "") {
                    root._storeTranslation(root._pendingKey, res);
                }
            } else {
                console.error("[TranslationService] Process exited with code:", exitCode);
            }
        }
    }

    FileView {
        id: langsCacheFile
        path: "file://" + root._langsCachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && Array.isArray(parsed.languages) && parsed.languages.length > 5) {
                    root.availableLanguages = parsed.languages;
                    const age = Date.now() - (Number(parsed.fetchedAt) || 0);
                    if (age >= 0 && age < root._langsTtlMs) {
                        return;
                    }
                }
            } catch (e) {}
            getLangsProc.running = true;
        }
        onLoadFailed: () => {
            getLangsProc.running = true;
        }
    }

    Process {
        id: getLangsProc
        command: ["sh", "-c", "command -v trans >/dev/null 2>&1 && trans -list-codes -no-bidi || true"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const output = this.text.trim();
                if (output.length > 0) {
                    let codes = output.split(/\s+/)
                        .filter(s => s.length >= 2 && s.length <= 8 && /^[a-z]+(-[A-Z]+)?$/.test(s))
                        .filter(s => s !== "auto")
                        .sort();

                    if (codes.length > 5) {
                        const fullList = ["auto", ...codes];
                        root.availableLanguages = fullList;
                        root._saveLangsCache(fullList);
                    }
                }
            }
        }
    }
}
