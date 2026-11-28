import Foundation

/// DIDL-Lite 解析：ContentDirectory Browse 结果 → 媒体对象
struct MediaItem: Identifiable, Hashable {
    let id: String            // objectID
    let title: String
    let isContainer: Bool      // 目录（专辑/艺术家/文件夹）
    let resURL: String?        // 文件直链（歌曲才有）
    let albumArtURI: String?  // 封面
    let artist: String?
    let album: String?
    let duration: String?     // "0:03:41"
}

final class DIDLParser {
    private static let parserQueue = DispatchQueue(label: "didl-parser")

    /// 解析 Browse 返回的 Result XML 片段
    static func items(fromDIDL xml: String) -> [MediaItem] {
        guard let data = xml.data(using: .utf8) else { return [] }
        var result: [MediaItem] = []
        let delegate = DIDLDelegate()
        let p = XMLParser(data: data)
        p.delegate = delegate
        if p.parse() {
            result = delegate.items
        }
        return result
    }

    /// 从 TrackMetaData（GetPositionInfo 返回的）提取标题
    static func title(fromMetaData xml: String) -> String? {
        let unescaped = XMLValue.unescape(xml)
        return XMLValue.first("dc:title", in: unescaped)
    }
}

private final class DIDLDelegate: NSObject, XMLParserDelegate {
    var items: [MediaItem] = []
    private var currentID = ""
    private var currentTitle = ""
    private var currentRes: String?
    private var currentArt: String?
    private var currentArtist: String?
    private var currentAlbum: String?
    private var currentDuration: String?
    private var isContainer = false
    private var currentText = ""
    private var textTarget: String? // 正在收集哪个字段的文本

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        currentText = ""
        let local = qName ?? name
        switch local {
        case "container":
            isContainer = true
            currentID = attrs["id"] ?? ""
        case "item":
            isContainer = false
            currentID = attrs["id"] ?? ""
        case "res":
            currentRes = nil
            currentDuration = attrs["duration"]
            textTarget = "res"
        case "albumArtURI", "upnp:albumArtURI":
            textTarget = "art"
        case "dc:title", "title":
            textTarget = "title"
        case "upnp:artist", "dc:creator", "artist", "creator":
            textTarget = "artist"
        case "upnp:album", "album":
            textTarget = "album"
        default:
            textTarget = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if textTarget != nil { currentText += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = qName ?? name
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch textTarget {
        case "res": currentRes = text.isEmpty ? nil : text
        case "art": currentArt = text.isEmpty ? nil : text
        case "title": currentTitle = text
        case "artist": currentArtist = text.isEmpty ? nil : text
        case "album": currentAlbum = text.isEmpty ? nil : text
        default: break
        }
        textTarget = nil
        currentText = ""

        if local == "container" || local == "item" {
            if !currentID.isEmpty {
                items.append(MediaItem(
                    id: currentID,
                    title: currentTitle,
                    isContainer: local == "container",
                    resURL: currentRes,
                    albumArtURI: currentArt,
                    artist: currentArtist,
                    album: currentAlbum,
                    duration: currentDuration))
            }
            currentID = ""; currentTitle = ""; currentRes = nil
            currentArt = nil; currentArtist = nil; currentAlbum = nil; currentDuration = nil
        }
    }
}
