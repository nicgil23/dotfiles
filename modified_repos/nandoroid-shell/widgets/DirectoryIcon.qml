import QtQuick
import Quickshell
import Quickshell.Io
import "../core"
import "../core/functions"

/**
 * Directory and File icon component.
 * Resolves common file extensions in JS (0 subprocesses) and only
 * spawns `file --mime` for unknown extensions, with bounded sourceSize.
 */
Image {
    id: root
    required property var fileModelData
    asynchronous: true
    cache: true
    sourceSize: Qt.size(64, 64)
    fillMode: Image.PreserveAspectFit

    readonly property string _ext: {
        if (!fileModelData || fileModelData.fileIsDir || !fileModelData.filePath) return "";
        const base = String(fileModelData.filePath).split("/").pop() || "";
        const dot = base.lastIndexOf(".");
        return dot > 0 ? base.substring(dot + 1).toLowerCase() : "";
    }

    readonly property string _fastMimeIcon: {
        if (!fileModelData || fileModelData.fileIsDir) return "";
        const e = _ext;
        if (!e) return "";
        if (["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg", "avif"].includes(e)) return "IMAGE";
        if (["mp4", "mkv", "webm", "mov", "avi", "flv"].includes(e)) return "video-x-generic";
        if (["mp3", "flac", "wav", "ogg", "oga", "m4a", "opus"].includes(e)) return "audio-x-generic";
        if (e === "pdf") return "application-pdf";
        if (["zip", "tar", "gz", "xz", "bz2", "zst", "7z", "rar"].includes(e)) return "application-x-archive";
        if (["txt", "md", "log", "csv", "ini", "toml", "yaml", "yml", "conf"].includes(e)) return "text-plain";
        if (["json", "js", "ts", "py", "sh", "qml", "lua", "c", "cpp", "h", "rs", "go", "html", "css"].includes(e)) return "text-x-script";
        return "";
    }

    source: {
        if (!fileModelData) return "";
        if (fileModelData.fileIsDir) {
            const pictures = FileUtils.trimFileProtocol(Directories.pictures);
            const home = FileUtils.trimFileProtocol(Directories.home);
            if (fileModelData.filePath === pictures) return Quickshell.iconPath("folder-pictures");
            if (fileModelData.filePath === home) return Quickshell.iconPath("user-home");
            return Quickshell.iconPath("inode-directory");
        }
        if (_fastMimeIcon === "IMAGE") return "file://" + fileModelData.filePath;
        if (_fastMimeIcon !== "") return Quickshell.iconPath(_fastMimeIcon, "application-x-zerosize");
        return Quickshell.iconPath("application-x-zerosize");
    }

    onStatusChanged: {
        if (status === Image.Error)
            source = Quickshell.iconPath("error");
    }

    Process {
        running: fileModelData && !fileModelData.fileIsDir && root._fastMimeIcon === ""
        command: ["file", "--mime", "-b", fileModelData ? (fileModelData.filePath || "") : ""]
        stdout: StdioCollector {
            onStreamFinished: {
                const mime = text.split(";")[0].replace("/", "-");
                const path = "file://" + root.fileModelData.filePath;
                root.source = (Images.validImageTypes.some(t => mime === `image-${t}`)) ? path : Quickshell.iconPath(mime, "image-missing");
            }
        }
    }
}
