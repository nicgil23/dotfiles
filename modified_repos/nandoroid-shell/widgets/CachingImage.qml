import QtQuick
import "../core"
import "../services"

/**
 * High-performance image component with persistent disk caching via ThumbnailService.
 * - Discrete WebP cache buckets in ~/.cache/nandoroid/thumbnails.
 * - Supports both local images and videos (via ffmpeg frame extraction).
 * - Zero per-miss mkdir spawns and zero grabToImage cropping distortion.
 */
Item {
    id: root

    property string imagePath: ""
    property int maxCacheSize: 512
    property int fillMode: Image.PreserveAspectCrop
    property int status: staticImg.status

    readonly property bool isRemote: ThumbnailService.isRemoteUrl(imagePath)
    readonly property int bucket: ThumbnailService.bucketFor(maxCacheSize)
    readonly property string normalizedPath: ThumbnailService.normalizePath(imagePath)
    readonly property bool isVideo: ThumbnailService.isVideoPath(normalizedPath)
    readonly property string cacheFilePath: (!isRemote && normalizedPath !== "") ? ThumbnailService.thumbPath(normalizedPath, bucket) : ""

    readonly property string encodedSourcePath: {
        if (!normalizedPath) return "";
        if (isRemote) return imagePath;
        return "file://" + normalizedPath.split('/').map(s => encodeURIComponent(s)).join('/');
    }

    property int _retryNonce: 0
    property bool _requested: false

    function _loadSource() {
        _requested = false;
        if (!imagePath || normalizedPath === "") {
            staticImg.source = "";
            return;
        }
        if (isRemote) {
            staticImg.source = imagePath;
            return;
        }
        staticImg.source = "file://" + cacheFilePath;
    }

    Image {
        id: staticImg
        anchors.fill: parent
        asynchronous: true
        cache: true
        fillMode: root.fillMode
        sourceSize.width: root.bucket
        sourceSize.height: root.bucket
        smooth: true

        onStatusChanged: {
            if (root.isRemote || !root.cacheFilePath) return;

            if (status === Image.Error && source.toString().indexOf(ThumbnailService.cacheDir) !== -1) {
                if (!root._requested) {
                    root._requested = true;
                    ThumbnailService.request(root.normalizedPath, root.cacheFilePath, root.bucket);
                } else if (!root.isVideo) {
                    // Cache file could not be loaded even after generation attempt — fallback to original
                    source = root.encodedSourcePath;
                }
            }
        }
    }

    Connections {
        target: ThumbnailService
        function onReady(dstPath) {
            if (dstPath === root.cacheFilePath && root.cacheFilePath !== "") {
                root._retryNonce++;
                staticImg.source = "file://" + root.cacheFilePath + "?r=" + root._retryNonce;
            }
        }
        function onFailed(dstPath) {
            if (dstPath === root.cacheFilePath && !root.isVideo && root.encodedSourcePath !== "") {
                staticImg.source = root.encodedSourcePath;
            }
        }
    }

    onImagePathChanged: _loadSource()
    onCacheFilePathChanged: _loadSource()
    Component.onCompleted: _loadSource()
}
