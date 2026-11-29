import Foundation

/// LRC 歌词：时间轴解析 + 从 NAS 直链拉取边车 .lrc
@MainActor
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    struct Line: Identifiable {
        let id = UUID()
        var time: Double
        var text: String
    }

    @Published private(set) var lines: [Line] = []
    @Published private(set) var loading: Bool = false

    private init() {}

    /// 从曲目的直链推导歌词地址：同目录同名换 .lrc，其次 .txt
    static func lyricsURL(for trackURL: String) -> String? {
        guard let u = URL(string: trackURL) else { return nil }
        let name = (u.lastPathComponent as NSString).deletingPathExtension
        for ext in ["lrc", "txt"] {
            let s = u.deletingLastPathComponent().appendingPathComponent(name + "." + ext).absoluteString
            if s != trackURL { return s }
        }
        return nil
    }

    func load(for track: MediaItem) async {
        guard let urlStr = track.resURL, let lyricsURL = Self.lyricsURL(for: urlStr) else {
            lines = []; return
        }
        guard let url = URL(string: lyricsURL) else { lines = []; return }
        loading = true
        defer { loading = false }
        if let (data, _) = try? await URLSession.shared.data(from: url) {
            let text = String(decoding: data, as: UTF8.self)
            lines = Self.parse(text)
        } else {
            lines = []
        }
    }

    /// 解析 LRC：[mm:ss.xx] 或 [mm:ss] 或 [hh:mm:ss] 时间戳，支持多行
    static func parse(_ text: String) -> [Line] {
        var out: [Line] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            var times: [Double] = []
            var content = ""
            let ns = NSString(string: line)
            let re = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2})(?:\.(\d{1,3}))?\]([^\[\]]*)"#)
            if let re {
                let range = NSRange(location: 0, length: ns.length)
                re.enumerateMatches(in: line, options: [], range: range, result: { m, _, _ in
                    guard let m else { return }
                    func cap(_ i: Int) -> String {
                        let r = m.range(at: i)
                        return r.location == NSNotFound ? "" : ns.substring(with: r)
                    }
                    let h = Int(cap(1)) ?? 0
                    let mi = Int(cap(2)) ?? 0
                    let sec = Double(cap(3)) ?? 0
                    times.append(Double(h) * 3600 + Double(mi) * 60 + sec)
                    content += cap(4)
                })
            } else {
                content = line
            }
            content = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if times.isEmpty { continue }
            for t in times { out.append(Line(time: t, text: content)) }
        }
        out.sort { $0.time < $1.time }
        return out
    }

    /// 给定播放进度，返回当前高亮行索引
    static func currentLineIndex(lines: [Line], at position: Double) -> Int {
        var idx = 0
        for (i, l) in lines.enumerated() {
            if l.time <= position { idx = i } else { break }
        }
        return idx
    }
}
