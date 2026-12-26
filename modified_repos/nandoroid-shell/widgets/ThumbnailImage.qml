import QtQuick
import Qt5Compat.GraphicalEffects
import "../core"

/**
 * Robust Thumbnail image component.
 * Uses CachingImage for persistent disk cache (~/.cache/nandoroid/thumbnails).
 * Callers can override maxCacheSize (e.g. 64 for small icons) and set radius: 0
 * when an ancestor already applies a rounded mask to avoid nested FBOs.
 */
Item {
    id: root

    required property string sourcePath
    property int fillMode: Image.PreserveAspectCrop
    property real radius: 10 * Appearance.effectiveScale
    property int maxCacheSize: 512

    CachingImage {
        id: internalImage
        anchors.fill: parent
        imagePath: root.sourcePath
        fillMode: root.fillMode
        maxCacheSize: root.maxCacheSize

        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        layer.enabled: root.radius > 0
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: internalImage.width
                height: internalImage.height
                radius: root.radius
            }
        }
    }
}
