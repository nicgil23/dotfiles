pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../core"

/**
 * Centralized persistent thumbnail generator & coordinator.
 * Uses discrete size buckets and bounded worker concurrency so
 * carousels, grids, and icon views share WebP thumbnails in
 * ~/.cache/nandoroid/thumbnails without racing or fragmenting cache sizes.
 */
Singleton {
    id: root

    readonly property string cacheDir: Directories.genericCache + "/nandoroid/thumbnails"
    readonly property string makeThumbScript: Quickshell.shellPath("scripts/wallpaper/make_thumb.sh")
    readonly property int maxWorkers: 4

    property var _queue: []
    property var _inFlight: ({})
    property var _failedSet: ({})
    property int _activeCount: 0

    signal ready(string dstPath)
    signal failed(string dstPath)

    function bucketFor(size) {
        const s = Number(size) || 512;
        if (s <= 96) return 128;
        if (s <= 320) return 384;
        if (s <= 560) return 512;
        return 768;
    }

    function normalizePath(path) {
        if (!path) return "";
        let p = String(path);
        if (p.startsWith("file://")) p = p.substring(7);
        try { p = decodeURIComponent(p); } catch (e) {}
        return p;
    }

    function isVideoPath(path) {
        const lower = String(path || "").toLowerCase();
        return lower.endsWith(".mp4") || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".mov");
    }

    function isRemoteUrl(path) {
        const s = String(path || "").toLowerCase();
        return s.startsWith("http://") || s.startsWith("https://");
    }

    function thumbPath(srcPath, targetSize) {
        const norm = normalizePath(srcPath);
        if (norm === "" || isRemoteUrl(norm)) return "";
        const bucket = bucketFor(targetSize);
        return cacheDir + "/" + Qt.md5(norm) + "_" + bucket + ".webp";
    }

    function request(srcPath, dstPath, targetSize) {
        const norm = normalizePath(srcPath);
        if (norm === "" || !dstPath || isRemoteUrl(norm)) return;
        if (_inFlight[dstPath] || _failedSet[dstPath]) {
            if (_failedSet[dstPath]) root.failed(dstPath);
            return;
        }
        // Avoid duplicate queue entries
        for (let i = 0; i < _queue.length; i++) {
            if (_queue[i].dst === dstPath) return;
        }
        _queue.push({ src: norm, dst: dstPath, bucket: bucketFor(targetSize) });
        _drainQueue();
    }

    function _drainQueue() {
        while (_activeCount < maxWorkers && _queue.length > 0) {
            const job = _queue.shift();
            if (_inFlight[job.dst]) continue;
            _inFlight[job.dst] = true;
            _activeCount++;
            workerComponent.createObject(root, {
                srcPath: job.src,
                dstPath: job.dst,
                bucket: job.bucket
            });
        }
    }

    Component {
        id: workerComponent
        Process {
            property string srcPath: ""
            property string dstPath: ""
            property int bucket: 512

            command: [root.makeThumbScript, srcPath, dstPath, String(bucket)]
            running: true

            onExited: (exitCode) => {
                delete root._inFlight[dstPath];
                root._activeCount = Math.max(0, root._activeCount - 1);
                if (exitCode === 0) {
                    root.ready(dstPath);
                } else {
                    root._failedSet[dstPath] = true;
                    root.failed(dstPath);
                }
                root._drainQueue();
                this.destroy();
            }
        }
    }
}
