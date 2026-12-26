pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../core/functions" as Functions

/**
 * TranslationService.qml
 * Handles text translation using 'translate-shell' (trans) with:
 * - Upstream v1.6 engine fallback (google -> bing), language detection & transliteration
 * - Persistent 30d cache for available languages + names (~/.cache/nandoroid/trans_langs.json)
 * - In-memory LRU cache (50 entries) for recent translations
 */
Singleton {
    id: root

    property string translatedText: ""
    property string transliteratedText: ""
    property string secondTranslatedText: transliteratedText
    property bool hasTransliteration: transliteratedText.length > 0
    property bool canTransliterate: true
    property string pendingText: ""
    property string detectedLanguage: ""
    property bool isTranslating: translateProc.running
    property var availableLanguages: ["auto", "en", "id", "ja", "zh", "ko", "fr", "de", "es", "it", "ru", "pt"]
    property var languageNamesMap: ({})
    property string currentQuery: ""

    readonly property var engines: ["google", "bing"]
    readonly property var engineDisplayNames: ({ "google": "Google", "bing": "Bing" })
    property string preferredEngine: "google"
    property string lastEngine: ""
    property string status: "idle" // "idle" | "ok" | "failed"

    property string pendingSource: ""
    property string pendingTarget: ""
    property int requestId: 0

    // Persistent language list cache (30d TTL) + in-memory LRU translation cache
    readonly property string _langsCachePath: Directories.genericCache + "/nandoroid/trans_langs.json"
    readonly property real _langsTtlMs: 30 * 24 * 60 * 60 * 1000
    readonly property int _maxTransEntries: 50
    property var _transCache: ({})
    property var _transOrder: []
    property string _pendingKey: ""

    function _storeTranslation(key, entry) {
        if (!key) return;
        const idx = _transOrder.indexOf(key);
        if (idx !== -1) _transOrder.splice(idx, 1);
        _transOrder.push(key);
        _transCache[key] = entry;
        while (_transOrder.length > _maxTransEntries) {
            const oldest = _transOrder.shift();
            delete _transCache[oldest];
        }
    }

    function _saveLangsCache(langs, namesMap) {
        const payload = JSON.stringify({ fetchedAt: Date.now(), languages: langs, namesMap: namesMap });
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._langsCachePath
        ]);
    }

    function engineOrder() {
        const preferred = root.engines.includes(root.preferredEngine) ? root.preferredEngine : root.engines[0];
        return [preferred, ...root.engines.filter(e => e !== preferred)];
    }

    function buildCommand(text, source, target) {
        const esc = Functions.StringUtils.shellSingleQuoteEscape;
        const qText = `'${esc(text)}'`;
        const qSource = `'${esc(source)}'`;
        let qTarget;
        if (root.canTransliterate) {
            const tEsc = esc(target);
            qTarget = `'${tEsc}+@${tEsc}'`;
        } else {
            qTarget = `'${esc(target)}'`;
        }
        const order = root.engineOrder();

        let lines = [];
        if (source === "auto") {
            lines.push(`DET_CODE=''`);
        }
        for (let i = 0; i < order.length; i++) {
            const eng = `'${esc(order[i])}'`;
            if (source === "auto") {
                lines.push(`if [ -z "$DET_CODE" ]; then DET_CODE=$(trans -e ${eng} -identify -no-ansi -- ${qText} 2>/dev/null | awk '/Code/{print $2; exit}'); fi`);
            }
            lines.push(`RES=$(trans -brief -e ${eng} -s ${qSource} -t ${qTarget} -- ${qText} 2>/dev/null)`);
            lines.push(`RC=$?`);
            lines.push(`if [ $RC -eq 0 ] && [ -n "$RES" ]; then printf '__OK__:${order[i]}\\n'; ${source === "auto" ? 'printf \'__LANG__:%s\\n\' "$DET_CODE"; ' : ''}printf '%s\\n' "$RES"; exit 0; fi`);
        }
        lines.push(`printf '__FAIL__\\n'`);
        lines.push(`exit 1`);

        return ["bash", "-c", lines.join("\n")];
    }

    function parseResult(buffer, inputText) {
        const raw = (buffer || "").trim();
        if (raw.length === 0) return { main: "", translit: "" };
        let lines = raw.split(/\r?\n/).filter(l => l.length > 0);
        if (lines.length === 0) return { main: "", translit: "" };
        if (lines.length === 1) return { main: lines[0], translit: "" };

        const inp = (inputText || "").trim();
        const inputLines = inp.length > 0 ? inp.split(/\r?\n/).length : 1;
        let tr = "", tl = "";
        if (lines.length === inputLines * 2) {
            tr = lines.slice(0, inputLines).join("\n");
            tl = lines.slice(inputLines).join("\n");
        } else if (lines.length === inputLines + 1) {
            tr = lines.slice(0, inputLines).join("\n");
            tl = lines.slice(inputLines).join("\n");
        } else {
            const mid = lines.length >> 1;
            tr = lines.slice(0, mid).join("\n");
            tl = lines.slice(mid).join("\n");
        }
        tr = tr.trim();
        tl = tl.trim();
        if (tl.length > 0 && tl === tr) tl = "";
        return { main: tr, translit: tl };
    }

    function translate(text, source, target) {
        const cleanText = (text || "").trim();
        root.currentQuery = cleanText;
        if (cleanText.length === 0) {
            if (translateProc.running) translateProc.running = false;
            root.translatedText = "";
            root.transliteratedText = "";
            root.detectedLanguage = "";
            root.lastEngine = "";
            root.status = "idle";
            return;
        }

        const s = source || "auto";
        const t = target || "en";
        const key = `${s}|${t}|${cleanText}`;

        if (_transCache[key] !== undefined) {
            if (translateProc.running) translateProc.running = false;
            const cached = _transCache[key];
            root.translatedText = cached.main;
            root.transliteratedText = cached.translit;
            root.detectedLanguage = cached.detected || "";
            root.lastEngine = cached.engine || "";
            root.status = "ok";
            return;
        }

        const wasRunning = translateProc.running;
        if (wasRunning) translateProc.running = false;

        if (root.pendingTarget !== t) {
            root.canTransliterate = true;
        }

        root.requestId++;
        const reqId = root.requestId;
        translateProc.requestId = reqId;
        root.pendingSource = s;
        root.pendingTarget = t;
        root.pendingText = cleanText;
        root._pendingKey = key;
        root.detectedLanguage = "";
        root.status = "idle";

        translateProc.command = buildCommand(cleanText, s, t);
        translateProc.buffer = "";
        translateProc.succeeded = false;
        translateProc.headerDone = false;
        if (wasRunning) {
            Qt.callLater(() => {
                if (translateProc.requestId === reqId) translateProc.running = true;
            });
        } else {
            translateProc.running = true;
        }
    }

    Process {
        id: translateProc
        command: []
        running: false
        property string buffer: ""
        property int requestId: -1
        property bool succeeded: false
        property bool headerDone: false
        property bool canTransliterate: true
        stdout: SplitParser {
            onRead: (line) => {
                const textLine = line.toString();
                if (!translateProc.headerDone) {
                    translateProc.headerDone = true;
                    if (textLine.startsWith("__OK__:")) {
                        translateProc.succeeded = true;
                        root.lastEngine = textLine.substring("__OK__:".length);
                    }
                    return;
                }
                if (textLine.startsWith("__LANG__:")) {
                    root.detectedLanguage = textLine.substring("__LANG__:".length).trim();
                    return;
                }
                if (translateProc.buffer === "") {
                    translateProc.buffer = textLine;
                } else {
                    translateProc.buffer += "\n" + textLine;
                }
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
            if (translateProc.requestId !== root.requestId || root.currentQuery.length === 0) return;

            if (translateProc.succeeded && exitCode === 0) {
                const parsed = root.parseResult(translateProc.buffer, root.pendingText);
                root.translatedText = parsed.main;
                root.transliteratedText = parsed.translit;
                const hasSecond = parsed.translit.length > 0;
                translateProc.canTransliterate = hasSecond;
                root.canTransliterate = hasSecond;
                if (root.lastEngine !== "") root.preferredEngine = root.lastEngine;
                root._storeTranslation(root._pendingKey, {
                    main: parsed.main,
                    translit: parsed.translit,
                    detected: root.detectedLanguage,
                    engine: root.lastEngine
                });
                root.status = "ok";
            } else {
                console.error("[TranslationService] All engines failed. Exit code:", exitCode);
                root.translatedText = "";
                root.transliteratedText = "";
                root.status = "failed";
            }
        }
    }

    FileView {
        id: langsCacheFile
        path: "file://" + root._langsCachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && Array.isArray(parsed.languages) && parsed.languages.length > 5 && parsed.namesMap) {
                    root.languageNamesMap = parsed.namesMap;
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
        command: ["sh", "-c", "command -v trans >/dev/null 2>&1 && trans -list-all -no-ansi -no-bidi || true"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const output = this.text.trim();
                if (output.length > 0) {
                    let lines = output.split('\n');
                    let codes = [];
                    let map = {};
                    const regex = /^([a-z]{2,3}(?:-[A-Za-z]+)?)\s+(.+?)\s{2,}(.+)$/i;
                    for (let i = 0; i < lines.length; i++) {
                        let match = lines[i].match(regex);
                        if (match && match[1] && match[2]) {
                            let code = match[1];
                            let name = match[2].trim();
                            if (code !== "auto") {
                                codes.push(code);
                                map[code] = name;
                            }
                        }
                    }
                    codes.sort();
                    if (codes.length > 5) {
                        const fullList = ["auto", ...codes];
                        root.languageNamesMap = map;
                        root.availableLanguages = fullList;
                        root._saveLangsCache(fullList, map);
                    }
                }
            }
        }
    }
}
