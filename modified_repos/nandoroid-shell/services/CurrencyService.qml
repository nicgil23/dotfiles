pragma Singleton

import "../core"
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool loading: false
    property string errorMessage: ""
    property var rates: ({
        "USD": 0.0,
        "EUR": 0.0,
        "JPY": 0.0,
        "GBP": 0.0
    })

    readonly property string _cachePath: Directories.genericCache + "/nandoroid/currency_cache.json"
    readonly property real _cacheTtlMs: 6 * 60 * 60 * 1000
    property var _ratesByBase: ({})

    property string baseCurrency: (Config.ready && Config.options.appearance.currencyWidget) ? Config.options.appearance.currencyWidget.baseCurrency : "IDR"
    property string quote1: (Config.ready && Config.options.appearance.currencyWidget) ? Config.options.appearance.currencyWidget.quote1 : "USD"
    property string quote2: (Config.ready && Config.options.appearance.currencyWidget) ? Config.options.appearance.currencyWidget.quote2 : "EUR"
    property string quote3: (Config.ready && Config.options.appearance.currencyWidget) ? Config.options.appearance.currencyWidget.quote3 : "JPY"
    property string quote4: (Config.ready && Config.options.appearance.currencyWidget) ? Config.options.appearance.currencyWidget.quote4 : "GBP"

    readonly property bool widgetEnabled: Config.ready && Config.options.appearance.currencyWidget && Config.options.appearance.currencyWidget.showOnDesktop

    // Only re-fetch when baseCurrency changes (quotes are all already present in root.rates)
    onBaseCurrencyChanged: {
        if (root.widgetEnabled) refresh(false)
    }

    function _todayIso() {
        const d = new Date()
        return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0")
    }

    function _saveDiskCache() {
        const payload = JSON.stringify(root._ratesByBase)
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root._cachePath
        ])
    }

    FileView {
        id: cacheFile
        path: "file://" + root._cachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text())
                if (parsed && typeof parsed === "object") {
                    root._ratesByBase = parsed
                    const key = (root.baseCurrency || "").toUpperCase()
                    if (parsed[key] && parsed[key].rates) {
                        root.rates = parsed[key].rates
                    }
                }
            } catch (e) {}
        }
    }

    function buildUrl() {
        if (!root.baseCurrency) return ""
        var baseLo = root.baseCurrency.toLowerCase()
        return "https://latest.currency-api.pages.dev/v1/currencies/" + encodeURIComponent(baseLo) + ".json"
    }

    function doRefresh(force = false) {
        if (!force && !root.widgetEnabled) return

        const baseKey = (root.baseCurrency || "").toUpperCase()
        if (!force && baseKey && root._ratesByBase[baseKey]) {
            const entry = root._ratesByBase[baseKey]
            const age = Date.now() - (Number(entry.fetchedAt) || 0)
            if (entry.rates && (entry.date === root._todayIso() || (age >= 0 && age < root._cacheTtlMs))) {
                root.rates = entry.rates
                root.errorMessage = ""
                return
            }
        }

        var url = buildUrl()
        if (!url) {
            root.errorMessage = "No base currency"
            return
        }

        root.loading = true
        root.errorMessage = ""

        var xhr = new XMLHttpRequest()
        xhr.open("GET", url)
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                root.loading = false
                if (xhr.status === 200) {
                    try {
                        var data = JSON.parse(xhr.responseText)
                        var baseLo = root.baseCurrency.toLowerCase()
                        var r = data[baseLo] || {}
                        var out = {}
                        for (var key in r) {
                            out[key.toUpperCase()] = r[key] ? (1 / r[key]) : 0.0
                        }
                        root.rates = out
                        root.errorMessage = ""

                        root._ratesByBase[baseKey] = {
                            date: data.date || root._todayIso(),
                            fetchedAt: Date.now(),
                            rates: out
                        }
                        root._saveDiskCache()
                    } catch (e) {
                        root.errorMessage = "Parse error"
                    }
                } else {
                    root.errorMessage = xhr.status === 0 ? "No network" : "HTTP " + xhr.status
                }
            }
        }
        xhr.send()
    }

    Timer {
        id: debounceTimer
        interval: 150
        running: false
        repeat: false
        property bool forceNext: false
        onTriggered: {
            const f = forceNext
            forceNext = false
            root.doRefresh(f)
        }
    }

    function refresh(force = false) {
        if (!force && !root.widgetEnabled) return
        debounceTimer.forceNext = debounceTimer.forceNext || force
        debounceTimer.restart()
    }

    Timer {
        id: autoRefreshTimer
        interval: 6 * 60 * 60 * 1000
        running: root.widgetEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh(false)
    }
}
