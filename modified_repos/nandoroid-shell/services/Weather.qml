pragma Singleton

import "../core"
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Singleton service for fetching and managing weather data from wttr.in.
 * Optimized for sub-millisecond local cache loading on startup.
 */
Singleton {
    id: root

    // --- State ---
    property bool loading: false
    property var current: ({
        temp: "--",
        condition: "Checking...",
        icon: "cloudy",
        humidity: "--",
        windSpeed: "--",
        feelsLike: "--"
    })
    
    property list<var> hourly: [] 
    property list<var> daily: []  
    property string location: ""
    property var lastUpdateTime: null
    
    property string todayHigh: "--"
    property string todayLow: "--"
    property string status: "Idle"
    property bool wttrInHealthy: true
    property var lastWttrInFail: 0
    property bool _isFallbackCycle: false

    // --- Paths (Cleaned from file:// for shell compatibility) ---
    function cleanPath(p) {
        let s = p.toString();
        if (s.indexOf("file://") === 0) return s.substring(7);
        return s;
    }

    readonly property string cacheDir: cleanPath(Directories.home) + "/.cache/nandoroid"
    readonly property string cachePath: cacheDir + "/weather.json"
    readonly property string geoCachePath: cacheDir + "/weather_geo.json"
    readonly property real geoManualTtlMs: 7 * 24 * 60 * 60 * 1000
    readonly property real geoIpTtlMs: 6 * 60 * 60 * 1000

    property var _geoCache: ({ manual: {}, ip: null })
    property var _lastRawPayload: null
    property string _lastPayloadUnit: "C"
    property string _pendingGeoKey: ""

    // --- Config Helpers ---
    readonly property string unit: (Config.ready && Config.options.weather) ? (Config.options.weather.unit || "C") : "C"
    readonly property string provider: (Config.ready && Config.options.weather) ? (Config.options.weather.provider || "open-meteo") : "open-meteo"
    readonly property bool autoLocation: (Config.ready && Config.options.weather) ? Config.options.weather.autoLocation : true
    readonly property string manualLocation: (Config.ready && Config.options.weather) ? (Config.options.weather.location || "") : ""
    readonly property bool serviceEnabled: (Config.ready && Config.options.weather) ? Config.options.weather.enable : true
    readonly property int updateInterval: {
        if (!Config.ready || !Config.options.weather) return 30;
        const val = parseInt(Config.options.weather.updateInterval);
        return (isNaN(val) || val <= 0) ? 30 : val;
    }

    property double nextUpdateTime: 0

    onUnitChanged: {
        if (root._lastRawPayload !== null) {
            root._reapplyUnitFromCache();
        } else {
            root.fetch(true, true);
        }
    }
    onProviderChanged: root.fetch(true, true)
    onAutoLocationChanged: root.fetch(true, true)
    onManualLocationChanged: root.fetch(true, true)
    onServiceEnabledChanged: {
        if (root.serviceEnabled)
            root.fetch(true)
        else
            root.scheduleNext()
    }

    onUpdateIntervalChanged: {
        root.nextUpdateTime = Date.now() + (updateInterval * 60000);
        root.scheduleNext();
    }

    function _saveGeoCache() {
        const payload = JSON.stringify(root._geoCache);
        Quickshell.execDetached([
            "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
            "sh", payload, root.geoCachePath
        ]);
    }

    FileView {
        id: geoCacheFile
        path: "file://" + root.geoCachePath
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                if (parsed && typeof parsed === "object") {
                    root._geoCache = {
                        manual: (parsed.manual && typeof parsed.manual === "object") ? parsed.manual : {},
                        ip: parsed.ip || null
                    };
                }
            } catch (e) {}
        }
    }

    // --- Fetch Logic ---
    function fetch(silent = false, force = false) {
        if (Config.ready && Config.options.weather && !Config.options.weather.enable) {
            return;
        }

        if (loading && !silent && !force) {
            return;
        }

        // Prevent redundant fetching if data is fresh (less than 5 mins old)
        if (!force && silent && lastUpdateTime !== null) {
            const diff = (new Date().getTime() - lastUpdateTime.getTime()) / 60000;
            if (diff < 5) return; 
        }
        
        root._isFallbackCycle = false; // Reset cycle on new manual/timer fetch
        root.status = "Connecting...";
        if (!silent) loading = true;
        
        // Reset processes
        weatherProc.running = false;
        ipLocProc.running = false;
        geocodingProc.running = false;
        openMeteoProc.running = false;
        
        if (root.provider === "wttr.in") {
            weatherProc.running = true;
        } else {
            // Default: Open-Meteo (requires location first)
            fallbackTrigger();
        }
    }

    function fallbackTrigger() {
        root.status = "Finding location...";
        
        if (root.autoLocation || root.manualLocation.trim() === "") {
            const ipEntry = root._geoCache.ip;
            if (ipEntry && ipEntry.lat && ipEntry.lon && (Date.now() - (Number(ipEntry.ts) || 0)) < root.geoIpTtlMs) {
                root.fetchOpenMeteo(String(ipEntry.lat), String(ipEntry.lon), String(ipEntry.displayName || "Local"));
                return;
            }
            ipLocProc.running = false;
            ipLocProc.running = true;
        } else {
            const cleanKey = root.manualLocation.split(',')[0].replace(/Regency/g, '').trim().toLowerCase();
            const manualMap = root._geoCache.manual || {};
            const entry = manualMap[cleanKey];
            if (entry && entry.lat && entry.lon && (Date.now() - (Number(entry.ts) || 0)) < root.geoManualTtlMs) {
                root.fetchOpenMeteo(String(entry.lat), String(entry.lon), String(entry.displayName || root.manualLocation));
                return;
            }
            root._pendingGeoKey = cleanKey;
            geocodingProc.running = false;
            geocodingProc.running = true;
        }
    }

    // One-shot scheduler — replaces 60s repeating watchdog.
    // After each fetch completes or on any nextUpdateTime change,
    // scheduleNext() recalculates the exact interval to the next deadline.
    Timer {
        id: scheduleTimer
        repeat: false
        onTriggered: {
            if (Config.ready && Config.options.weather && !Config.options.weather.enable) return;
            const now = Date.now();
            if (root.nextUpdateTime > 0) {
                if (now >= root.nextUpdateTime) root.fetch(true);
            } else {
                root.nextUpdateTime = now + (root.updateInterval * 60000);
            }
            root.scheduleNext();
        }
    }

    function scheduleNext() {
        if (Config.ready && Config.options.weather && !Config.options.weather.enable) {
            scheduleTimer.stop();
            return;
        }
        if (root.nextUpdateTime > 0) {
            scheduleTimer.interval = Math.max(1000, root.nextUpdateTime - Date.now());
        } else {
            scheduleTimer.interval = root.updateInterval * 60000;
        }
        scheduleTimer.start();
    }

    Component.onCompleted: {
        startupFetchTimer.start();
        root.scheduleNext();
    }

    Component.onDestruction: {
        weatherProc.terminate();
        ipLocProc.terminate();
        geocodingProc.terminate();
        openMeteoProc.terminate();
    }

    Timer {
        id: startupFetchTimer
        interval: 100 
        onTriggered: {
            if (Config.ready) root.fetch(true);
            else { interval = 500; start(); }
        }
    }

    Process {
        id: weatherProc
        command: {
            const cleanLoc = root.autoLocation ? "" : root.manualLocation.split(',')[0].replace(/Regency/g, '').trim();
            const url = "https://wttr.in/" + cleanLoc + "?format=j1";
            return ["curl", "-sfL", "-m", "10", "--connect-timeout", "5", url];
        }

        onExited: (exitCode) => {
            if (exitCode !== 0) {
                if (!root._isFallbackCycle) {
                    root._isFallbackCycle = true;
                    root.wttrInHealthy = false;
                    root.lastWttrInFail = new Date().getTime();
                    fallbackTrigger();
                } else {
                    root.status = "Offline / API Error";
                    root.loading = false;
                }
            } else {
                root.status = "Updated via wttr.in";
                root.loading = false;
            }
        }
        
        stdout: StdioCollector {
            onStreamFinished: {
                const results = this.text.trim();
                Qt.callLater(() => {
                    try {
                        if (results === "") return;
                        const data = JSON.parse(results);
                        processWeatherData(data);
                    } catch (e) {}
                });
            }
        }
    }

    FileView {
        id: cacheFileWriter
        path: "file://" + root.cachePath
        onLoaded: {
            try {
                const trimmed = text().trim();
                if (trimmed !== "" && trimmed.indexOf("{") === 0) {
                    const data = JSON.parse(trimmed);
                    root.processWeatherData(data, true);
                }
            } catch (e) {}
        }
    }

    Process {
        id: ipLocProc
        command: ["curl", "-sfL", "-m", "10", "http://ip-api.com/json/"]
        stdout: StdioCollector {
            onStreamFinished: {
                const results = this.text.trim();
                Qt.callLater(() => {
                    try {
                        if (!results) throw "Empty response";
                        const data = JSON.parse(results);
                        if (data.status === "success") {
                            root._geoCache.ip = {
                                lat: data.lat.toString(),
                                lon: data.lon.toString(),
                                displayName: data.city,
                                ts: Date.now()
                            };
                            root._saveGeoCache();
                            root.fetchOpenMeteo(data.lat.toString(), data.lon.toString(), data.city);
                        } else {
                            throw data.message || "Unknown error";
                        }
                    } catch(e) { 
                        root.status = "Location Error";
                        root.loading = false;
                    }
                });
            }
        }
    }

    Process {
        id: geocodingProc
        command: {
            let cleanLoc = root.manualLocation.split(',')[0].replace(/Regency/g, '').trim();
            const url = "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(cleanLoc) + "&count=1&language=en&format=json";
            return ["curl", "-sfL", "-m", "15", url];
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const results = this.text.trim();
                Qt.callLater(() => {
                    try {
                        const data = results ? JSON.parse(results) : null;
                        if (data && data.results && data.results.length > 0) {
                            const res = data.results[0];
                            const displayName = res.admin1 ? (res.name + ", " + res.admin1) : res.name;
                            if (root._pendingGeoKey !== "") {
                                if (!root._geoCache.manual) root._geoCache.manual = {};
                                root._geoCache.manual[root._pendingGeoKey] = {
                                    lat: res.latitude.toString(),
                                    lon: res.longitude.toString(),
                                    displayName: displayName,
                                    ts: Date.now()
                                };
                                root._saveGeoCache();
                            }
                            root.fetchOpenMeteo(res.latitude.toString(), res.longitude.toString(), displayName);
                        } else {
                            ipLocProc.running = false;
                            ipLocProc.running = true;
                        }
                    } catch(e) { 
                        ipLocProc.running = false;
                        ipLocProc.running = true;
                    }
                });
            }
        }
    }

    function fetchOpenMeteo(lat, lon, cityName) {
        root.location = cityName;
        openMeteoProc.lat = lat;
        openMeteoProc.lon = lon;
        openMeteoProc.running = true;
    }

    Process {
        id: openMeteoProc
        property string lat: ""
        property string lon: ""
        command: {
            if (!lat || !lon) return ["true"];
            const tempUnit = root.unit === "F" ? "&temperature_unit=fahrenheit" : "";
            const windUnit = root.unit === "F" ? "&wind_speed_unit=mph" : "&wind_speed_unit=kmh";
            const url = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lon}${tempUnit}${windUnit}&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m&hourly=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto`;
            return ["curl", "-sfL", "-m", "15", url];
        }
        
        onExited: (exitCode) => {
            if (exitCode !== 0) {
                if (!root._isFallbackCycle) {
                    root._isFallbackCycle = true;
                    root.status = "API Error, retrying...";
                    weatherProc.running = true; // Try wttr.in as last resort
                } else {
                    root.status = "Offline / API Error";
                    root.loading = false;
                }
            } else {
                root.loading = false;
            }
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const results = this.text.trim();
                Qt.callLater(() => {
                    try {
                        if (!results) return;
                        const data = JSON.parse(results);
                        processWeatherData(data); 
                        root.status = "Updated via fallback";
                    } catch(e) {}
                });
            }
        }
    }

    function _convertTemp(val, fromUnit, toUnit) {
        const n = Number(val);
        if (isNaN(n) || fromUnit === toUnit) return Math.round(n);
        return Math.round(toUnit === "F" ? (n * 9 / 5 + 32) : ((n - 32) * 5 / 9));
    }

    function _convertWind(val, fromUnit, toUnit) {
        const n = Number(val);
        if (isNaN(n) || fromUnit === toUnit) return Math.round(n);
        return Math.round(toUnit === "F" ? (n * 0.621371) : (n / 0.621371));
    }

    function _reapplyUnitFromCache() {
        const actualData = root._lastRawPayload;
        if (!actualData) return;
        if (actualData.current_condition) {
            processWttrInData(actualData);
        } else if (actualData.current) {
            processOpenMeteoData(actualData, root._lastPayloadUnit);
        }
    }

    function processWeatherData(data, fromCache = false) {
        if (!data) return;

        let actualData = data;
        let fetchedAt = Date.now();
        let payloadUnit = root.unit;

        // Support wrapped cache schema { fetchedAt, provider, fetchedUnit, location, payload }
        if (data.payload && typeof data.payload === "object") {
            actualData = data.payload;
            fetchedAt = Number(data.fetchedAt) || 0;
            payloadUnit = data.fetchedUnit || root.unit;
            if (fromCache && data.location) root.location = String(data.location);
        } else if (data.data && !data.current_condition && !data.current) {
            actualData = data.data;
            if (fromCache) fetchedAt = 0;
        } else if (fromCache) {
            fetchedAt = 0; // Legacy cache without timestamp: do not block fresh fetch
        }

        root._lastRawPayload = actualData;
        root._lastPayloadUnit = payloadUnit;

        if (!fromCache) {
            const wrapped = JSON.stringify({
                fetchedAt: fetchedAt,
                provider: root.provider,
                fetchedUnit: payloadUnit,
                location: root.location,
                payload: actualData
            });
            Quickshell.execDetached([
                "sh", "-c", 'mkdir -p "$(dirname "$2")" && printf "%s" "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"',
                "sh", wrapped, root.cachePath
            ]);
            root.lastUpdateTime = new Date(fetchedAt);
            root.nextUpdateTime = fetchedAt + (root.updateInterval * 60000);
            root.scheduleNext();
        } else if (fetchedAt > 0) {
            root.lastUpdateTime = new Date(fetchedAt);
            root.nextUpdateTime = fetchedAt + (root.updateInterval * 60000);
            root.scheduleNext();
        }

        if (actualData.current_condition) {
            processWttrInData(actualData);
        } else if (actualData.current) {
            processOpenMeteoData(actualData, payloadUnit);
        }
    }

    function processWttrInData(data) {
        const cur = data.current_condition[0];
        root.location = data.nearest_area ? (data.nearest_area[0].areaName[0].value) : "Unknown";
        
        root.current = {
            temp: root.unit === "C" ? cur.temp_C : cur.temp_F,
            feelsLike: root.unit === "C" ? cur.FeelsLikeC : cur.FeelsLikeF,
            condition: cur.weatherDesc[0].value,
            icon: mapWeatherIcon(cur.weatherCode, true),
            humidity: cur.humidity,
            windSpeed: root.unit === "C" ? cur.windspeedKmph : cur.windspeedMiles
        }

        let hourlyList = [];
        if (data.weather && data.weather.length > 0) {
            const today = data.weather[0];
            root.todayHigh = root.unit === "C" ? today.maxtempC : today.maxtempF;
            root.todayLow = root.unit === "C" ? today.mintempC : today.mintempF;
            
            const todayHourly = today.hourly || [];
            const tomorrow = data.weather[1] ? (data.weather[1].hourly || []) : [];
            const allHourly = todayHourly.concat(tomorrow);
            
            const nowHour = new Date().getHours() * 100;
            let startIndex = allHourly.findIndex(h => parseInt(h.time) >= nowHour);
            if (startIndex === -1) startIndex = 0;

            for (let i = startIndex; i < startIndex + 6 && i < allHourly.length; i++) {
                const h = allHourly[i];
                hourlyList.push({
                    time: formatHour(h.time),
                    temp: root.unit === "C" ? h.tempC : h.tempF,
                    icon: mapWeatherIcon(h.weatherCode, isDaytime(h.time)),
                    condition: h.weatherDesc[0].value
                });
            }
        }
        root.hourly = hourlyList;

        let dailyList = [];
        if (data.weather) {
            for (let i = 0; i < Math.min(data.weather.length, 3); i++) {
                const d = data.weather[i];
                dailyList.push({
                    date: i === 0 ? "Today" : formatDate(d.date),
                    maxTemp: root.unit === "C" ? d.maxtempC : d.maxtempF,
                    minTemp: root.unit === "C" ? d.mintempC : d.mintempF,
                    icon: mapWeatherIcon(d.hourly[4]?.weatherCode || "113", true)
                });
            }
        }
        root.daily = dailyList;
    }

    function processOpenMeteoData(data, payloadUnit = root.unit) {
        const cur = data.current;
        const daily = data.daily;
        const hourly = data.hourly;

        root.current = {
            temp: root._convertTemp(cur.temperature_2m, payloadUnit, root.unit).toString(),
            feelsLike: root._convertTemp(cur.apparent_temperature, payloadUnit, root.unit).toString(),
            condition: wmoToDesc(cur.weather_code),
            icon: mapWeatherIcon(wmoToWwo(cur.weather_code), cur.is_day === 1),
            humidity: Math.round(cur.relative_humidity_2m).toString(),
            windSpeed: root._convertWind(cur.wind_speed_10m, payloadUnit, root.unit).toString()
        }

        if (daily && daily.temperature_2m_max && daily.temperature_2m_max.length > 0) {
            root.todayHigh = root._convertTemp(daily.temperature_2m_max[0], payloadUnit, root.unit).toString();
            root.todayLow = root._convertTemp(daily.temperature_2m_min[0], payloadUnit, root.unit).toString();
        }

        let hourlyList = [];
        if (hourly && hourly.time) {
            const now = new Date();
            const nowIdx = hourly.time.findIndex(t => new Date(t) > now) || 0;
            const startIdx = Math.max(0, nowIdx - 1);
            
            for (let i = startIdx; i < startIdx + 6; i++) {
                if (!hourly.time[i]) break;
                hourlyList.push({
                    time: formatHour(((new Date(hourly.time[i]).getHours()) * 100).toString()),
                    temp: root._convertTemp(hourly.temperature_2m[i], payloadUnit, root.unit).toString(),
                    icon: mapWeatherIcon(wmoToWwo(hourly.weather_code[i]), i >= startIdx && i <= startIdx + 12 ? cur.is_day === 1 : true),
                    condition: wmoToDesc(hourly.weather_code[i])
                });
            }
        }
        root.hourly = hourlyList;

        let dailyList = [];
        if (daily && daily.time) {
            for (let i = 0; i < Math.min(daily.time.length, 3); i++) {
                dailyList.push({
                    date: i === 0 ? "Today" : formatDate(daily.time[i]),
                    maxTemp: root._convertTemp(daily.temperature_2m_max[i], payloadUnit, root.unit).toString(),
                    minTemp: root._convertTemp(daily.temperature_2m_min[i], payloadUnit, root.unit).toString(),
                    icon: mapWeatherIcon(wmoToWwo(daily.weather_code[i]), true)
                });
            }
        }
        root.daily = dailyList;
    }

    function wmoToWwo(wmo) {
        if (wmo === 0) return 113;
        if (wmo === 1) return 113;
        if (wmo === 2) return 116;
        if (wmo === 3) return 119;
        if (wmo === 45 || wmo === 48) return 248;
        if (wmo >= 51 && wmo <= 55) return 266;
        if (wmo >= 61 && wmo <= 65) return 296;
        if (wmo >= 71 && wmo <= 75) return 332;
        if (wmo >= 80 && wmo <= 82) return 299;
        if (wmo >= 95) return 389;
        return 119;
    }

    function wmoToDesc(wmo) {
        const map = {
            0: "Clear Sky", 1: "Mainly Clear", 2: "Partly Cloudy", 3: "Overcast",
            45: "Foggy", 48: "Rime Fog",
            51: "Light Drizzle", 53: "Moderate Drizzle", 55: "Dense Drizzle",
            56: "Light Freezing Drizzle", 57: "Dense Freezing Drizzle",
            61: "Slight Rain", 63: "Moderate Rain", 65: "Heavy Rain",
            66: "Light Freezing Rain", 67: "Heavy Freezing Rain",
            71: "Slight Snowfall", 73: "Moderate Snowfall", 75: "Heavy Snowfall",
            77: "Snow Grains",
            80: "Slight Rain Showers", 81: "Moderate Rain Showers", 82: "Violent Rain Showers",
            85: "Slight Snow Showers", 86: "Heavy Snow Showers",
            95: "Thunderstorm", 96: "Thunderstorm with Hail", 99: "Thunderstorm with Heavy Hail"
        }
        return map[wmo] || "Cloudy";
    }

    function isDaytime(timeStr) {
        let h = parseInt(timeStr) / 100;
        return h >= 6 && h <= 18;
    }

    function formatHour(timeStr) {
        let h = parseInt(timeStr) / 100;
        if (h === 0) return "12 AM";
        if (h === 12) return "12 PM";
        return h > 12 ? (h - 12) + " PM" : h + " AM";
    }

    function formatDate(dateStr) {
        const date = new Date(dateStr);
        const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        return days[date.getDay()];
    }

    function mapWeatherIcon(code, isDay) {
        const c = parseInt(code);
        if (c === 113) return isDay ? "clear_day" : "clear_night";
        if (c === 116) return isDay ? "partly_cloudy_day" : "partly_cloudy_night";
        if (c === 119 || c === 122) return "cloudy";
        if ([143, 248, 260].includes(c)) return "haze_fog_dust_smoke";
        if ([176, 263, 266, 293, 296].includes(c)) return isDay ? "rain_with_sunny_light" : "rain_with_cloudy_light";
        if ([299, 302, 305, 308, 353, 356, 359].includes(c)) return "heavy_rain";
        if ([311, 314].includes(c)) return "mixed_rain_hail_sleet";
        if ([179, 323, 326, 368].includes(c)) return isDay ? "snow_with_sunny_light" : "snow_with_cloudy_light";
        if ([227, 230, 329, 332, 335, 338, 371].includes(c)) return "heavy_snow";
        if ([317, 320, 362, 365].includes(c)) return "mixed_rain_snow";
        if ([200, 386, 389, 392, 395].includes(c)) return "strong_thunderstorms";
        return "cloudy";
    }
}
