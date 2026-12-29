pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../core"
import "../core/functions" as Functions
import "."

/**
 * DisplayService — Full-featured monitor, workspace rule, and display preset manager for Hyprland.
 *
 * Key guarantees:
 * - Reads ALL monitors (`hyprctl monitors all -j`), including disabled ones.
 * - Uses accurate logical dimensions (width/scale, height/scale, rotated for 90°/270°).
 * - Live preview applies via a single `hyprctl --batch` without touching disk until confirmed.
 * - Atomic persistence writes `~/.config/hypr/nandoroid/displays.conf` (monitors first, workspace rules second).
 * - Separate Display Presets stored in `~/.config/nandoroid/display-presets/*.json` with optional hotplug auto-apply.
 */
Singleton {
    id: root

    signal monitorsRefreshed()
    signal workspaceRulesRefreshed()
    signal presetsRefreshed()
    signal presetApplied(string name)

    // ── Paths ──
    readonly property string homeDir: Functions.FileUtils.trimFileProtocol(Directories.home)
    readonly property string displaysConfPath: HyprlandCompat.isLua
        ? `${homeDir}/.config/hypr/nandoroid/displays.lua`
        : `${homeDir}/.config/hypr/nandoroid/displays.conf`
    readonly property string legacyPersistencePath: HyprlandCompat.isLua
        ? `${homeDir}/.config/hypr/nandoroid/user_persistence.lua`
        : `${homeDir}/.config/hypr/nandoroid/user_persistence.conf`
    readonly property string presetsDir: Directories.displayPresetsPath
    readonly property string presetsTrashDir: Functions.FileUtils.trimFileProtocol(Directories.cache) + "/display-presets-trash"

    // ── Live State ──
    property var allMonitors: []            // Enriched list from `hyprctl monitors all -j`
    property var workspaceRules: ({})       // { "1": { monitor: "HDMI-A-1", isDefault: true, persistent: true }, ... }
    property var persistedMonitorMeta: ({}) // { "HDMI-A-1": { vrr: 2, bitdepth: 10 }, ... } parsed from displays.conf
    property var presets: []                // Loaded from ~/.config/nandoroid/display-presets/*.json
    property string activePresetSlug: ""
    property bool identifying: false
    property bool isBusy: false

    // Hotplug tracking
    property bool _pendingHotplugCheck: false
    property double _ignoreHotplugUntil: 0

    // ── Pure Math & Mode Helpers ──

    function isRotated(transform) {
        const t = parseInt(transform) || 0;
        return t === 1 || t === 3 || t === 5 || t === 7;
    }

    function logicalSize(width, height, scale, transform) {
        const w = Math.max(1, Number(width) || 1920);
        const h = Math.max(1, Number(height) || 1080);
        const s = Math.max(0.25, Number(scale) || 1.0);
        const rot = isRotated(transform);
        return {
            width: Math.round((rot ? h : w) / s),
            height: Math.round((rot ? w : h) / s)
        };
    }

    function parseMode(modeStr) {
        if (!modeStr) return null;
        const m = String(modeStr).match(/^(\d+)x(\d+)@([\d.]+)Hz$/i);
        if (!m) return null;
        const w = parseInt(m[1]);
        const h = parseInt(m[2]);
        const hz = parseFloat(m[3]);
        return {
            width: w,
            height: h,
            resolution: `${w}x${h}`,
            refreshRate: hz,
            hzKey: hz.toFixed(2),
            label: `${w}x${h}@${hz.toFixed(2)}Hz`
        };
    }

    function dedupeModes(rawModes) {
        if (!Array.isArray(rawModes)) return [];
        const seen = {};
        const out = [];
        for (let i = 0; i < rawModes.length; i++) {
            const parsed = parseMode(rawModes[i]);
            if (!parsed) continue;
            const key = `${parsed.resolution}@${parsed.hzKey}`;
            if (seen[key]) continue;
            seen[key] = true;
            out.push(parsed);
        }
        out.sort((a, b) => {
            const areaDiff = (b.width * b.height) - (a.width * a.height);
            if (areaDiff !== 0) return areaDiff;
            return b.refreshRate - a.refreshRate;
        });
        return out;
    }

    function getResolutions(monitor) {
        if (!monitor) return [];
        const modes = monitor.dedupedModes || dedupeModes(monitor.availableModes || []);
        const seen = {};
        const res = [];
        for (let i = 0; i < modes.length; i++) {
            if (!seen[modes[i].resolution]) {
                seen[modes[i].resolution] = true;
                res.push(modes[i].resolution);
            }
        }
        if (monitor.width > 0 && monitor.height > 0) {
            const cur = `${monitor.width}x${monitor.height}`;
            if (!seen[cur]) res.unshift(cur);
        }
        return res;
    }

    function getRefreshRatesForResolution(monitor, resolution) {
        if (!monitor || !resolution) return [60.0];
        const modes = monitor.dedupedModes || dedupeModes(monitor.availableModes || []);
        const rates = [];
        const seen = {};
        for (let i = 0; i < modes.length; i++) {
            if (modes[i].resolution === resolution) {
                const k = modes[i].hzKey;
                if (!seen[k]) {
                    seen[k] = true;
                    rates.push(modes[i].refreshRate);
                }
            }
        }
        rates.sort((a, b) => b - a);
        return rates.length > 0 ? rates : [60.0];
    }

    function closestRefreshRate(monitor, resolution, targetHz) {
        const rates = getRefreshRatesForResolution(monitor, resolution);
        if (rates.length === 0) return Number(targetHz) || 60.0;
        let best = rates[0];
        let bestDiff = Math.abs(rates[0] - targetHz);
        for (let i = 1; i < rates.length; i++) {
            const d = Math.abs(rates[i] - targetHz);
            if (d < bestDiff) {
                bestDiff = d;
                best = rates[i];
            }
        }
        return best;
    }

    function friendlyMonitorName(m) {
        if (!m) return "";
        const make = (m.make || "").trim();
        const model = (m.model || "").trim();
        if (m.name && (m.name.startsWith("eDP") || m.name.startsWith("LVDS") || m.name.startsWith("DSI"))) {
            const shortMake = make.split(" ")[0] || "Built-in";
            return `${shortMake} Display`;
        }
        if (make && model) {
            const shortMake = make.split(" ")[0];
            return `${shortMake} ${model}`;
        }
        return (m.description || m.name || "").trim();
    }

    function monitorStateFromLive(m) {
        const modes = dedupeModes(m.availableModes || []);
        let w = m.width || 0;
        let h = m.height || 0;
        let hz = Number(m.refreshRate) || 0;
        if ((w <= 0 || h <= 0) && modes.length > 0) {
            w = modes[0].width;
            h = modes[0].height;
            hz = modes[0].refreshRate;
        }
        if (w <= 0) w = 1920;
        if (h <= 0) h = 1080;
        if (hz <= 0) hz = 60.0;

        const mirrorOf = (m.mirrorOf && m.mirrorOf !== "none") ? String(m.mirrorOf) : "";
        const persisted = root.persistedMonitorMeta[m.name] || {};
        let vrr = 0;
        if (persisted.vrr !== undefined) {
            vrr = persisted.vrr;
        } else if (typeof m.vrr === "boolean") {
            vrr = m.vrr ? 1 : 0;
        } else {
            vrr = parseInt(m.vrr) || 0;
        }

        const is10Bit = persisted.bitdepth === 10 || String(m.currentFormat || "").includes("2101010");

        return {
            name: m.name,
            description: m.description || "",
            friendlyName: friendlyMonitorName(m),
            isInternal: !!(m.name && (m.name.startsWith("eDP") || m.name.startsWith("LVDS") || m.name.startsWith("DSI"))),
            disabled: !!m.disabled,
            width: w,
            height: h,
            refreshRate: Number(hz.toFixed(2)),
            x: Math.round(Number(m.x) || 0),
            y: Math.round(Number(m.y) || 0),
            scale: Number((Number(m.scale) || 1.0).toFixed(2)),
            transform: parseInt(m.transform) || 0,
            mirrorOf: mirrorOf,
            vrr: vrr,
            bitdepth: is10Bit ? 10 : 8
        };
    }

    function snapshotCurrentMonitors() {
        const snap = {};
        for (let i = 0; i < root.allMonitors.length; i++) {
            const m = root.allMonitors[i];
            snap[m.name] = monitorStateFromLive(m);
        }
        return snap;
    }

    function cloneObj(obj) {
        return JSON.parse(JSON.stringify(obj || {}));
    }

    // ── Layout Validation & Arrangement Helpers ──

    function detectLayoutIssues(monitorStates) {
        const active = [];
        for (const name in monitorStates) {
            const m = monitorStates[name];
            if (!m || m.disabled || (m.mirrorOf && m.mirrorOf !== "")) continue;
            const sz = logicalSize(m.width, m.height, m.scale, m.transform);
            active.push({
                name: name,
                x: Math.round(m.x || 0),
                y: Math.round(m.y || 0),
                w: sz.width,
                h: sz.height
            });
        }
        if (active.length <= 1) {
            return { hasOverlap: false, hasGaps: false, message: "" };
        }

        let hasOverlap = false;
        for (let i = 0; i < active.length; i++) {
            for (let j = i + 1; j < active.length; j++) {
                const a = active[i], b = active[j];
                const ox = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
                const oy = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
                if (ox > 2 && oy > 2) {
                    hasOverlap = true;
                    break;
                }
            }
            if (hasOverlap) break;
        }

        // BFS adjacency: monitors touch if edges are within 4px and perpendicular projections overlap
        const visited = {};
        const queue = [0];
        visited[0] = true;
        let count = 1;
        while (queue.length > 0) {
            const idx = queue.shift();
            const a = active[idx];
            for (let j = 0; j < active.length; j++) {
                if (visited[j]) continue;
                const b = active[j];
                const horizTouch = (Math.abs((a.x + a.w) - b.x) <= 4 || Math.abs((b.x + b.w) - a.x) <= 4)
                    && (Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y) > 0);
                const vertTouch = (Math.abs((a.y + a.h) - b.y) <= 4 || Math.abs((b.y + b.h) - a.y) <= 4)
                    && (Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x) > 0);
                const overlaps = (Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x) > 0)
                    && (Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y) > 0);
                if (horizTouch || vertTouch || overlaps) {
                    visited[j] = true;
                    count++;
                    queue.push(j);
                }
            }
        }
        const hasGaps = count < active.length;

        let message = "";
        if (hasOverlap && hasGaps) message = I18nService.tr("Some monitors overlap and others have gaps");
        else if (hasOverlap) message = I18nService.tr("Monitors overlap — drag to separate or snap");
        else if (hasGaps) message = I18nService.tr("Gap detected between monitors — cursor may get stuck");

        return { hasOverlap, hasGaps, message };
    }

    function normalizePositions(monitorStates, anchorName) {
        const next = cloneObj(monitorStates);
        const names = Object.keys(next).filter(n => !next[n].disabled && !next[n].mirrorOf);
        if (names.length === 0) return next;

        let refX = 0, refY = 0;
        if (anchorName && next[anchorName] && !next[anchorName].disabled && !next[anchorName].mirrorOf) {
            refX = Math.round(next[anchorName].x || 0);
            refY = Math.round(next[anchorName].y || 0);
        } else {
            refX = Infinity;
            refY = Infinity;
            for (const n of names) {
                refX = Math.min(refX, Math.round(next[n].x || 0));
                refY = Math.min(refY, Math.round(next[n].y || 0));
            }
        }

        for (const n of names) {
            next[n].x = Math.round(next[n].x || 0) - refX;
            next[n].y = Math.round(next[n].y || 0) - refY;
        }
        return next;
    }

    function autoArrangeLeftToRight(monitorStates, primaryName) {
        const next = cloneObj(monitorStates);
        const names = Object.keys(next).filter(n => !next[n].disabled && !next[n].mirrorOf);
        if (names.length === 0) return next;

        names.sort((a, b) => {
            if (a === primaryName) return -1;
            if (b === primaryName) return 1;
            return (next[a].x || 0) - (next[b].x || 0);
        });

        const firstSz = logicalSize(next[names[0]].width, next[names[0]].height, next[names[0]].scale, next[names[0]].transform);
        let curX = 0;
        for (let i = 0; i < names.length; i++) {
            const m = next[names[i]];
            const sz = logicalSize(m.width, m.height, m.scale, m.transform);
            m.x = curX;
            m.y = i === 0 ? 0 : Math.round((firstSz.height - sz.height) / 2);
            curX += sz.width;
        }
        return next;
    }

    function alignMonitors(monitorStates, mode) {
        // mode: "top" | "center" | "bottom"
        const next = cloneObj(monitorStates);
        const names = Object.keys(next).filter(n => !next[n].disabled && !next[n].mirrorOf);
        if (names.length <= 1) return next;

        names.sort((a, b) => (next[a].x || 0) - (next[b].x || 0));
        const ref = next[names[0]];
        const refSz = logicalSize(ref.width, ref.height, ref.scale, ref.transform);

        let curX = 0;
        for (let i = 0; i < names.length; i++) {
            const m = next[names[i]];
            const sz = logicalSize(m.width, m.height, m.scale, m.transform);
            m.x = curX;
            if (mode === "top") m.y = 0;
            else if (mode === "bottom") m.y = refSz.height - sz.height;
            else m.y = Math.round((refSz.height - sz.height) / 2);
            curX += sz.width;
        }
        return next;
    }

    // ── Hyprland Command Generation ──

    function buildMonitorKeywordValue(cfg) {
        if (!cfg || !cfg.name) return "";
        if (cfg.disabled) return `${cfg.name},disable`;

        const scaleStr = Number(cfg.scale || 1.0).toFixed(2);
        let modeStr = "preferred";
        if (cfg.width > 0 && cfg.height > 0) {
            const hz = Number(cfg.refreshRate || 60.0);
            modeStr = `${Math.round(cfg.width)}x${Math.round(cfg.height)}@${hz.toFixed(2)}`;
        }

        if (cfg.mirrorOf && cfg.mirrorOf !== "" && cfg.mirrorOf !== "none") {
            return `${cfg.name},${modeStr},auto,${scaleStr},mirror,${cfg.mirrorOf}`;
        }

        const posStr = `${Math.round(cfg.x || 0)}x${Math.round(cfg.y || 0)}`;
        let cmd = `${cfg.name},${modeStr},${posStr},${scaleStr}`;
        const t = parseInt(cfg.transform) || 0;
        if (t !== 0) cmd += `,transform,${t}`;
        const vrr = parseInt(cfg.vrr) || 0;
        if (vrr > 0) cmd += `,vrr,${vrr}`;
        if (parseInt(cfg.bitdepth) === 10) cmd += `,bitdepth,10`;
        return cmd;
    }

    function buildLuaMonitorBlock(cfg) {
        if (!cfg || !cfg.name) return "";
        if (cfg.disabled) {
            return `hl.monitor({\n    output = "${cfg.name}",\n    disabled = true\n})`;
        }
        const scaleStr = Number(cfg.scale || 1.0).toFixed(2);
        let modeStr = "preferred";
        if (cfg.width > 0 && cfg.height > 0) {
            const hz = Number(cfg.refreshRate || 60.0);
            modeStr = `${Math.round(cfg.width)}x${Math.round(cfg.height)}@${hz.toFixed(2)}`;
        }
        let lines = [
            `    output = "${cfg.name}"`,
            `    mode = "${modeStr}"`,
            `    position = "${(cfg.mirrorOf && cfg.mirrorOf !== "") ? "auto" : `${Math.round(cfg.x || 0)}x${Math.round(cfg.y || 0)}`}"`,
            `    scale = ${scaleStr}`
        ];
        if (cfg.mirrorOf && cfg.mirrorOf !== "" && cfg.mirrorOf !== "none") {
            lines.push(`    mirror = "${cfg.mirrorOf}"`);
        } else {
            const t = parseInt(cfg.transform) || 0;
            if (t !== 0) lines.push(`    transform = ${t}`);
            const vrr = parseInt(cfg.vrr) || 0;
            if (vrr > 0) lines.push(`    vrr = ${vrr}`);
            if (parseInt(cfg.bitdepth) === 10) lines.push(`    bitdepth = 10`);
        }
        return `hl.monitor({\n${lines.join(",\n")}\n})`;
    }

    function orderedMonitorList(monitorStates) {
        const list = [];
        for (const name in monitorStates) {
            if (monitorStates[name]) list.push(monitorStates[name]);
        }
        // Enable normal monitors first, then mirrored, then disabled last (never hit 0 active monitors!)
        list.sort((a, b) => {
            const rank = m => m.disabled ? 2 : (m.mirrorOf ? 1 : 0);
            const rDiff = rank(a) - rank(b);
            if (rDiff !== 0) return rDiff;
            return String(a.name).localeCompare(String(b.name));
        });
        return list;
    }

    // ── Live Apply (Preview — does NOT touch disk!) ──

    function applyLiveMonitors(monitorStates) {
        const ordered = orderedMonitorList(monitorStates);
        if (ordered.length === 0) return;

        // Guard: never allow disabling all monitors
        const enabledCount = ordered.filter(m => !m.disabled).length;
        if (enabledCount === 0) {
            SnackbarService.show(I18nService.tr("At least one monitor must stay enabled"));
            return;
        }

        root._ignoreHotplugUntil = Date.now() + 4000;
        root.isBusy = true;

        if (HyprlandCompat.isLua) {
            const cmds = ordered.map(m => `eval ${buildLuaMonitorBlock(m)}`);
            Quickshell.execDetached(HyprlandCompat.batch(cmds));
        } else {
            const cmds = ordered.map(m => `keyword monitor ${buildMonitorKeywordValue(m)}`);
            Quickshell.execDetached(["hyprctl", "--batch", cmds.join(" ; ")]);
        }

        refreshAfterApplyTimer.restart();
    }

    // ── Atomic Persistence + Workspace Rule Application ──

    function commitConfiguration(monitorStates, workspaceRulesMap, applyWorkspacesNow) {
        root._ignoreHotplugUntil = Date.now() + 4000;
        root.isBusy = true;

        const ordered = orderedMonitorList(monitorStates || {});
        const enabledNames = {};
        for (let i = 0; i < ordered.length; i++) {
            if (!ordered[i].disabled) enabledNames[ordered[i].name] = true;
        }

        // Build clean displays.conf content
        let lines = [];
        if (HyprlandCompat.isLua) {
            lines.push("-- Managed by NAnDoroid Display Manager");
            lines.push("-- Monitors and permanent workspace assignments are persisted here automatically.");
            lines.push("");
            for (let i = 0; i < ordered.length; i++) {
                lines.push(buildLuaMonitorBlock(ordered[i]));
                lines.push("");
            }
        } else {
            lines.push("# Managed by NAnDoroid Display Manager");
            lines.push("# Monitors and permanent workspace assignments are persisted here automatically.");
            lines.push("");
            for (let i = 0; i < ordered.length; i++) {
                const val = buildMonitorKeywordValue(ordered[i]);
                if (val) lines.push(`monitor = ${val}`);
            }

            const wsIds = Object.keys(workspaceRulesMap || {})
                .map(k => parseInt(k))
                .filter(n => !isNaN(n) && n >= 1)
                .sort((a, b) => a - b);

            if (wsIds.length > 0) {
                lines.push("");
                lines.push("# Permanent Workspace Assignments");
                for (let i = 0; i < wsIds.length; i++) {
                    const idStr = String(wsIds[i]);
                    const rule = workspaceRulesMap[idStr];
                    if (!rule || !rule.monitor) continue;
                    let parts = [idStr, `monitor:${rule.monitor}`];
                    if (rule.isDefault) parts.push("default:true");
                    if (rule.persistent) parts.push("persistent:true");
                    lines.push(`workspace = ${parts.join(", ")}`);
                }
            }
            lines.push("");
        }

        const content = lines.join("\n");

        // Build runtime workspace move batch for active workspaces whose monitor is enabled
        const wsMoveCmds = [];
        if (applyWorkspacesNow && !HyprlandCompat.isLua) {
            const wsIds = Object.keys(workspaceRulesMap || {})
                .map(k => parseInt(k))
                .filter(n => !isNaN(n) && n >= 1)
                .sort((a, b) => a - b);

            for (let i = 0; i < wsIds.length; i++) {
                const idStr = String(wsIds[i]);
                const rule = workspaceRulesMap[idStr];
                if (!rule || !rule.monitor || !enabledNames[rule.monitor]) continue;
                // Only move if workspace already exists or is persistent
                const exists = HyprlandData.workspaceById && HyprlandData.workspaceById[wsIds[i]];
                if (exists || rule.persistent) {
                    wsMoveCmds.push(`dispatch moveworkspacetomonitor ${idStr} ${rule.monitor}`);
                }
            }
        }

        const pyScript = `
import os, sys, subprocess

displays_path = sys.argv[1]
legacy_path = sys.argv[2]
content = sys.argv[3]
do_reload = sys.argv[4] == "1"
ws_batch = sys.argv[5]

os.makedirs(os.path.dirname(displays_path), exist_ok=True)
tmp = displays_path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    f.write(content)
os.replace(tmp, displays_path)

# Remove legacy monitor lines from user_persistence.conf so they never conflict
if os.path.isfile(legacy_path) and legacy_path.endswith(".conf"):
    try:
        with open(legacy_path, "r", encoding="utf-8") as f:
            old_lines = f.readlines()
        cleaned = [ln for ln in old_lines if not ln.lstrip().startswith("monitor =") and not ln.lstrip().startswith("monitor=")]
        if len(cleaned) != len(old_lines):
            ltmp = legacy_path + ".tmp"
            with open(ltmp, "w", encoding="utf-8") as f:
                f.writelines(cleaned)
            os.replace(ltmp, legacy_path)
    except Exception:
        pass

if do_reload:
    subprocess.run(["hyprctl", "reload", "config-only"], check=False)
    if ws_batch:
        subprocess.run(["hyprctl", "--batch", ws_batch], check=False)
`;

        commitProc.command = [
            "python3", "-c", pyScript,
            root.displaysConfPath,
            root.legacyPersistencePath,
            content,
            applyWorkspacesNow ? "1" : "0",
            wsMoveCmds.join(" ; ")
        ];
        commitProc.running = true;
    }

    // ── Legacy compatibility wrappers (if anything external calls them) ──
    function applyMonitorSettings(opts) {
        if (!opts || !opts.name) return;
        const states = snapshotCurrentMonitors();
        if (!states[opts.name]) return;
        const cur = states[opts.name];
        if (opts.resolution && opts.resolution !== "preferred") {
            const parts = String(opts.resolution).split("x");
            if (parts.length === 2) {
                cur.width = parseInt(parts[0]) || cur.width;
                cur.height = parseInt(parts[1]) || cur.height;
            }
        }
        if (opts.refreshRate !== undefined) cur.refreshRate = Number(opts.refreshRate);
        if (opts.x !== undefined) cur.x = Math.round(opts.x);
        if (opts.y !== undefined) cur.y = Math.round(opts.y);
        if (opts.scale !== undefined) cur.scale = Number(opts.scale);
        if (opts.transform !== undefined) cur.transform = parseInt(opts.transform);
        if (opts.mirror !== undefined) cur.mirrorOf = String(opts.mirror || "");
        applyLiveMonitors(states);
        commitConfiguration(states, root.workspaceRules, false);
    }

    // ── Identify Overlay Control ──

    function identifyMonitors() {
        refreshAll();
        root.identifying = true;
        identifyTimer.restart();
    }

    function stopIdentify() {
        root.identifying = false;
        identifyTimer.stop();
    }

    Timer {
        id: identifyTimer
        interval: 3200
        repeat: false
        onTriggered: root.identifying = false
    }

    // ── Display Presets (Dedicated, separate from Shell Theme Presets) ──

    function slugifyPresetName(name) {
        return String(name || "")
            .trim()
            .toLowerCase()
            .replace(/[^a-z0-9_\-\s]/g, "")
            .replace(/\s+/g, "_")
            .replace(/_+/g, "_")
            .replace(/^_|_$/g, "");
    }

    function currentConnectedSignature() {
        return root.allMonitors.map(m => m.name).sort();
    }

    function isPresetCompatible(preset) {
        if (!preset || !preset.monitors) return { compatible: false, missing: [], connectedCount: 0, totalCount: 0 };
        const liveNames = {};
        for (let i = 0; i < root.allMonitors.length; i++) liveNames[root.allMonitors[i].name] = true;
        const pNames = Object.keys(preset.monitors);
        const missing = pNames.filter(n => !liveNames[n]);
        return {
            compatible: missing.length === 0 && pNames.length > 0,
            missing: missing,
            connectedCount: pNames.length - missing.length,
            totalCount: pNames.length
        };
    }

    function savePreset(name, icon, monitorStates, workspaceRulesMap, autoApply, existingSlug) {
        const trimmed = String(name || "").trim();
        if (!trimmed) return false;
        const slug = existingSlug || slugifyPresetName(trimmed) || ("preset_" + Date.now());

        const mons = cloneObj(monitorStates || snapshotCurrentMonitors());
        const ws = cloneObj(workspaceRulesMap || root.workspaceRules);
        const signature = Object.keys(mons).sort();

        const payload = {
            version: 1,
            slug: slug,
            name: trimmed,
            icon: icon || "desktop_windows",
            savedAt: new Date().toISOString(),
            autoApply: !!autoApply,
            connectedSignature: signature,
            monitors: mons,
            workspaces: ws
        };

        const pyScript = `
import os, sys, json
presets_dir = sys.argv[1]
slug = sys.argv[2]
payload = json.loads(sys.argv[3])
os.makedirs(presets_dir, exist_ok=True)
path = os.path.join(presets_dir, slug + ".json")
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2, ensure_ascii=False)
os.replace(tmp, path)
`;
        savePresetProc.command = ["python3", "-c", pyScript, root.presetsDir, slug, JSON.stringify(payload)];
        savePresetProc.running = true;
        return true;
    }

    function togglePresetAutoApply(slug, enabled) {
        const preset = root.presets.find(p => p.slug === slug);
        if (!preset) return;
        const pyScript = `
import os, sys, json
presets_dir = sys.argv[1]
target_slug = sys.argv[2]
enabled = sys.argv[3] == "1"
target_sig = json.loads(sys.argv[4])

for fn in os.listdir(presets_dir):
    if not fn.endswith(".json"):
        continue
    p = os.path.join(presets_dir, fn)
    try:
        with open(p, "r", encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        continue
    s = data.get("slug") or fn[:-5]
    changed = False
    if s == target_slug:
        data["autoApply"] = enabled
        changed = True
    elif enabled and sorted(data.get("connectedSignature", [])) == sorted(target_sig):
        # Only one auto-apply preset per identical monitor combo
        if data.get("autoApply"):
            data["autoApply"] = False
            changed = True
    if changed:
        tmp = p + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, ensure_ascii=False)
        os.replace(tmp, p)
`;
        savePresetProc.command = [
            "python3", "-c", pyScript,
            root.presetsDir,
            slug,
            enabled ? "1" : "0",
            JSON.stringify(preset.connectedSignature || [])
        ];
        savePresetProc.running = true;
    }

    function deletePreset(slug) {
        const preset = root.presets.find(p => p.slug === slug);
        const label = preset ? preset.name : slug;
        const srcPath = `${root.presetsDir}/${slug}.json`;
        const trashPath = `${root.presetsTrashDir}/${slug}.json`;

        deletePresetProc.command = [
            "bash", "-c",
            'mkdir -p "$2" && mv -f "$1" "$3"',
            "sh", srcPath, root.presetsTrashDir, trashPath
        ];
        deletePresetProc.running = true;

        SnackbarService.show(
            I18nService.tr("Display preset deleted: ") + label,
            I18nService.tr("Undo"),
            () => {
                undoDeletePresetProc.command = [
                    "bash", "-c",
                    'mkdir -p "$2" && mv -f "$1" "$2/" || true',
                    "sh", trashPath, root.presetsDir
                ];
                undoDeletePresetProc.running = true;
            },
            SnackbarService.undoDuration
        );
    }

    function applyPreset(slugOrName, silent) {
        const needle = String(slugOrName || "").trim().toLowerCase();
        const preset = root.presets.find(p =>
            String(p.slug || "").toLowerCase() === needle ||
            String(p.name || "").toLowerCase() === needle
        );
        if (!preset) {
            if (!silent) SnackbarService.show(I18nService.tr("Display preset not found"));
            return false;
        }

        // Only apply monitors currently connected (keep disconnected ones out of live batch,
        // and ensure at least one connected monitor stays enabled!)
        const liveMap = {};
        for (let i = 0; i < root.allMonitors.length; i++) liveMap[root.allMonitors[i].name] = root.allMonitors[i];

        const targetMonitors = {};
        for (const mName in (preset.monitors || {})) {
            if (liveMap[mName]) {
                targetMonitors[mName] = cloneObj(preset.monitors[mName]);
            }
        }

        // Include any currently connected monitors not in the preset as-is so nothing disappears
        for (let i = 0; i < root.allMonitors.length; i++) {
            const m = root.allMonitors[i];
            if (!targetMonitors[m.name]) {
                targetMonitors[m.name] = monitorStateFromLive(m);
            }
        }

        // Safety: if all connected monitors would be disabled, force-enable the first one
        const activeCount = Object.keys(targetMonitors).filter(k => !targetMonitors[k].disabled).length;
        if (activeCount === 0) {
            const firstKey = Object.keys(targetMonitors)[0];
            if (firstKey) targetMonitors[firstKey].disabled = false;
        }

        const targetWorkspaces = cloneObj(preset.workspaces || {});
        root.activePresetSlug = preset.slug;
        applyLiveMonitors(targetMonitors);
        commitConfiguration(targetMonitors, targetWorkspaces, true);
        root.presetApplied(preset.name);
        if (!silent) {
            SnackbarService.show(I18nService.tr("Applied display preset: ") + preset.name);
        }
        return true;
    }

    function _checkHotplugAutoApply() {
        if (!root._pendingHotplugCheck) return;
        root._pendingHotplugCheck = false;
        if (Date.now() < root._ignoreHotplugUntil) return;

        const sig = currentConnectedSignature();
        if (sig.length === 0) return;
        const sigKey = sig.join("|");

        for (let i = 0; i < root.presets.length; i++) {
            const p = root.presets[i];
            if (!p.autoApply) continue;
            const pSig = (p.connectedSignature || Object.keys(p.monitors || {})).slice().sort().join("|");
            if (pSig === sigKey) {
                applyPreset(p.slug, true);
                SnackbarService.show(I18nService.tr("Auto-applied display preset: ") + p.name);
                return;
            }
        }
    }

    // ── Refresh Triggers ──

    function refreshAll() {
        readPersistedMetaProc.running = true;
        getAllMonitorsProc.running = true;
        getWorkspaceRulesProc.running = true;
        loadPresetsProc.running = true;
    }

    function refreshMonitors() {
        getAllMonitorsProc.running = true;
    }

    function refreshWorkspaceRules() {
        getWorkspaceRulesProc.running = true;
    }

    function refreshPresets() {
        loadPresetsProc.running = true;
    }

    Component.onCompleted: {
        refreshAll();
    }

    // ── Hyprland Hotplug Events ──

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const name = event.name;
            if (name === "monitoradded" || name === "monitoraddedv2" || name === "monitorremoved" || name === "monitorremovedv2") {
                if (Date.now() >= root._ignoreHotplugUntil) {
                    root._pendingHotplugCheck = true;
                }
                hotplugDebounceTimer.restart();
            } else if (name === "configreloaded") {
                configReloadDebounceTimer.restart();
            }
        }
    }

    Timer {
        id: hotplugDebounceTimer
        interval: 1200
        repeat: false
        onTriggered: {
            root.refreshMonitors();
            root.refreshWorkspaceRules();
        }
    }

    Timer {
        id: configReloadDebounceTimer
        interval: 400
        repeat: false
        onTriggered: {
            root.refreshWorkspaceRules();
        }
    }

    Timer {
        id: refreshAfterApplyTimer
        interval: 550
        repeat: false
        onTriggered: {
            root.isBusy = false;
            root.refreshMonitors();
            root.refreshWorkspaceRules();
            HyprlandData.updateMonitors();
            HyprlandData.updateWorkspaces();
        }
    }

    // ── Background Processes ──

    Process {
        id: readPersistedMetaProc
        command: [
            "python3", "-c",
            `
import os, sys, json, re
path = sys.argv[1]
meta = {}
if os.path.isfile(path) and path.endswith(".conf"):
    try:
        with open(path, "r", encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if not s.startswith("monitor"):
                    continue
                m = re.match(r"^monitor\\s*=\\s*(.+)$", s)
                if not m:
                    continue
                parts = [p.strip() for p in m.group(1).split(",")]
                if len(parts) < 2 or not parts[0]:
                    continue
                name = parts[0]
                info = {}
                i = 4
                while i < len(parts) - 1:
                    k = parts[i].lower()
                    v = parts[i + 1]
                    if k == "vrr":
                        try: info["vrr"] = int(v)
                        except Exception: pass
                        i += 2
                    elif k == "bitdepth":
                        try: info["bitdepth"] = int(v)
                        except Exception: pass
                        i += 2
                    else:
                        i += 1
                meta[name] = info
    except Exception:
        pass
print(json.dumps(meta))
`,
            root.displaysConfPath
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text.trim() || "{}");
                    root.persistedMonitorMeta = parsed;
                } catch (e) {}
            }
        }
    }

    Process {
        id: getAllMonitorsProc
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const rawText = this.text.trim();
                if (!rawText) return;
                try {
                    const rawList = JSON.parse(rawText);
                    const enriched = rawList.map(m => {
                        const deduped = root.dedupeModes(m.availableModes || []);
                        const state = root.monitorStateFromLive(m);
                        const logSz = root.logicalSize(state.width, state.height, state.scale, state.transform);
                        return Object.assign({}, m, {
                            dedupedModes: deduped,
                            resolutionsList: root.getResolutions(Object.assign({}, m, { dedupedModes: deduped })),
                            friendlyName: state.friendlyName,
                            isInternal: state.isInternal,
                            mirrorTarget: state.mirrorOf,
                            vrrMode: state.vrr,
                            bitdepth: state.bitdepth,
                            logicalWidth: logSz.width,
                            logicalHeight: logSz.height,
                            effectiveWidth: state.width,
                            effectiveHeight: state.height,
                            effectiveRefresh: state.refreshRate
                        });
                    });
                    // Stable ordering: enabled first (sorted by x, then id), then disabled
                    enriched.sort((a, b) => {
                        if (!!a.disabled !== !!b.disabled) return a.disabled ? 1 : -1;
                        if (a.x !== b.x) return a.x - b.x;
                        return (a.id || 0) - (b.id || 0);
                    });
                    root.allMonitors = enriched;
                    root.monitorsRefreshed();
                    if (root._pendingHotplugCheck) {
                        Qt.callLater(() => root._checkHotplugAutoApply());
                    }
                } catch (e) {
                    console.error("[DisplayService] Failed to parse monitors all -j:", e);
                }
            }
        }
    }

    Process {
        id: getWorkspaceRulesProc
        command: ["hyprctl", "workspacerules", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const rawText = this.text.trim();
                if (!rawText) return;
                try {
                    const list = JSON.parse(rawText);
                    const map = {};
                    if (Array.isArray(list)) {
                        for (let i = 0; i < list.length; i++) {
                            const r = list[i];
                            const wsStr = String(r.workspaceString || "").trim();
                            if (!/^\d+$/.test(wsStr)) continue;
                            if (!r.monitor) continue;
                            map[wsStr] = {
                                monitor: String(r.monitor),
                                isDefault: !!r.default,
                                persistent: !!r.persistent
                            };
                        }
                    }
                    root.workspaceRules = map;
                    root.workspaceRulesRefreshed();
                } catch (e) {
                    console.error("[DisplayService] Failed to parse workspacerules -j:", e);
                }
            }
        }
    }

    Process {
        id: loadPresetsProc
        command: [
            "python3", "-c",
            `
import os, sys, json
d = sys.argv[1]
out = []
if os.path.isdir(d):
    for fn in os.listdir(d):
        if not fn.endswith(".json"):
            continue
        p = os.path.join(d, fn)
        try:
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            if not isinstance(data, dict):
                continue
            if not data.get("slug"):
                data["slug"] = fn[:-5]
            if not data.get("name"):
                data["name"] = data["slug"].replace("_", " ")
            if not data.get("savedAt"):
                data["savedAt"] = ""
            out.append(data)
        except Exception:
            pass
out.sort(key=lambda x: x.get("savedAt", ""), reverse=True)
print(json.dumps(out))
`,
            root.presetsDir
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(this.text.trim() || "[]");
                    root.presets = Array.isArray(list) ? list : [];
                    root.presetsRefreshed();
                } catch (e) {
                    console.error("[DisplayService] Failed to parse display presets:", e);
                }
            }
        }
    }

    Process {
        id: commitProc
        onExited: {
            readPersistedMetaProc.running = true;
            refreshAfterApplyTimer.restart();
        }
    }

    Process {
        id: savePresetProc
        onExited: {
            root.refreshPresets();
        }
    }

    Process {
        id: deletePresetProc
        onExited: {
            root.refreshPresets();
        }
    }

    Process {
        id: undoDeletePresetProc
        onExited: {
            root.refreshPresets();
        }
    }
}
