import Foundation

/// DIDL-Lite 解析：ContentDirectory Browse 结果 → 媒体对象
struct MediaItem: Identifiable, Hashable, Codable {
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

    /// 解析 Browse 返回的 Result XML 片段（健壮：先清洗非法字符；XMLParser 失败则正则兜底）
    static func items(fromDIDL xml: String) -> [MediaItem] {
        let cleaned = sanitize(xml)
        if let data = cleaned.data(using: .utf8) {
            let delegate = DIDLDelegate()
            let p = XMLParser(data: data)
            p.delegate = delegate
            if p.parse(), !delegate.items.isEmpty {
                return delegate.items
            }
        }
        return regexParse(cleaned)
    }

    /// 去掉 XML 1.0 非法控制符（0x00-0x08 0x0B 0x0C 0x0E-0x1F），NAS 脏标签常含这些
    private static func sanitize(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s.unicodeScalars {
            let v = ch.value
            let ok = v == 0x9 || v == 0xA || v == 0xD || (v >= 0x20 && v != 0x7F) || v >= 0x80
            if ok { out.unicodeScalars.append(ch) }
        }
        return out
    }

    /// 正则兜底：逐块提取 container/item（id 允许出现在任意属性位置）
    private static func regexParse(_ xml: String) -> [MediaItem] {
        var result: [MediaItem] = []
        let pattern = #"<(container|item)\b[^>]*\bid="([^"]+)"[^>]*>(.*?)</\1>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = xml as NSString
        re.enumerateMatches(in: xml, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m = m, m.numberOfRanges >= 4 else { return }
            let kind = ns.substring(with: m.range(at: 1))
            let id = ns.substring(with: m.range(at: 2))
            let body = ns.substring(with: m.range(at: 3))

            let title = tagValue("dc:title", in: body) ?? id
            let res = tagValue("res", in: body)
            let art = tagValue("upnp:albumArtURI", in: body)
            let artist = tagValue("upnp:artist", in: body)
            let album = tagValue("upnp:album", in: body)
            let duration = attrValue("duration", tag: "res", in: body)

            result.append(MediaItem(id: id, title: title, isContainer: kind == "container",
                                    resURL: res, albumArtURI: art, artist: artist,
                                    album: album, duration: duration))
        }
        return result
    }

    private static func tagValue(_ tag: String, in body: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"<\#(tag)\b[^>]*>(.*?)</\#(tag)>"#,
                                                options: [.dotMatchesLineSeparators]) else { return nil }
        let ns = body as NSString
        guard let m = re.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2, m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// 取元素属性值（如 <res ... duration="0:03:41">），用正则捕获组精确命中
    private static func attrValue(_ attr: String, tag: String, in body: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"<\#(tag)\b[^>]*?\b\#(attr)=\"([^\"]*)\""#) else { return nil }
        let ns = body as NSString
        guard let m = re.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2, m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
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
    private var currentTag = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes attrs: [String: String] = [:]) {
        currentText = ""
        switch name {
        case "container":
            isContainer = true
            currentID = attrs["id"] ?? ""
            resetFields()
        case "item":
            isContainer = false
            currentID = attrs["id"] ?? ""
            resetFields()
        case "res":
            // 多 <res>（转码链）取第一个（原始资源），且空 res 不保留上个条目的残留
            if currentDuration == nil { currentDuration = attrs["duration"] }
            if currentRes == nil { currentRes = "" }
        default:
            currentTag = name
        }
    }

    private func resetFields() {
        currentTitle = ""; currentRes = nil; currentArt = nil
        currentArtist = nil; currentAlbum = nil; currentDuration = nil
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "container", "item":
            items.append(MediaItem(id: currentID, title: currentTitle.isEmpty ? currentID : currentTitle,
                                   isContainer: isContainer, resURL: currentRes,
                                   albumArtURI: currentArt, artist: currentArtist,
                                   album: currentAlbum, duration: currentDuration))
        case "dc:title": currentTitle = text
        case "res":
            if let r = currentRes, r.isEmpty, !text.isEmpty { currentRes = text }
            else if currentRes == nil { currentRes = text.isEmpty ? nil : text }
        case "upnp:albumArtURI": currentArt = text
        case "upnp:artist": currentArtist = text
        case "upnp:album": currentAlbum = text
        default: break
        }
        currentText = ""
    }
}
