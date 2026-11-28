import Foundation

/// 曲库：Browse fnos 的 ContentDirectory
/// MiniDLNA 结构：根 → Music → Album/Artist/All Music 分类 → 内容。
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var albums: [MediaItem] = []
    @Published var allSongs: [MediaItem] = []
    @Published var artists: [MediaItem] = []
    @Published var loading = false
    @Published var lastError: String?

    /// 专辑 → 曲目 缓存
    private var albumTracks: [String: [MediaItem]] = [:]

    private var soap: SoapClient? {
        guard let url = URL(string: AppConfig.mediaServerBase), !AppConfig.mediaServerBase.isEmpty else { return nil }
        return SoapClient(baseURL: url)
    }

    private init() {}

    /// 切换媒体服务器后调用：清缓存并重载
    func handleServerChanged() {
        albums = []
        allSongs = []
        artists = []
        albumTracks = [:]
        Task { await loadLibrary() }
    }

    // MARK: - Browse

    /// Browse 一个容器（objectID = "0" 为根），自动分页拉全
    func browse(objectID: String = "0", filter: String = "*", startIndex: Int = 0, count: Int = 500) async -> [MediaItem] {
        guard !AppConfig.mediaServerBase.isEmpty else { return [] }
        var out: [MediaItem] = []
        var offset = startIndex
        let page = count
        repeat {
            guard offset < 100_000 else { break }   // 分页安全上限
            let batch = await browsePage(objectID: objectID, filter: filter, startIndex: offset, count: page)
            out.append(contentsOf: batch)
            if batch.isEmpty { break }
            offset += batch.count
            if batch.count < page { break }
        } while true
        return out
    }

    @discardableResult
    private func browsePage(objectID: String, filter: String, startIndex: Int, count: Int, silent: Bool = false) async -> [MediaItem] {
        do {
            logd("Browse", "id=\(objectID) index=\(startIndex) → \(AppConfig.mediaServerBase)\(AppConfig.contentDirControlPath)")
            guard let soap else {
                logd("Browse", "未配置媒体服务器")
                return []
            }
            let xml = try await soap.call(
                serviceType: "urn:schemas-upnp-org:service:ContentDirectory:1",
                controlPath: AppConfig.contentDirControlPath,
                action: "Browse",
                args: [
                    ("ObjectID", objectID),
                    ("BrowseFlag", "BrowseDirectChildren"),
                    ("Filter", filter),
                    ("StartingIndex", "\(startIndex)"),
                    ("RequestedCount", "\(count)"),
                    ("SortCriteria", "")
                ])
            let inner = XMLValue.first("Result", in: xml) ?? ""
            let items = DIDLParser.items(fromDIDL: XMLValue.unescape(inner))
            if !silent {
                let names = items.prefix(6).map { ($0.isContainer ? "📁" : "🎵") + $0.title }
                logd("Browse", "id=\(objectID) OK: \(items.count) 项 (containers=\(items.filter(\.isContainer).count)) 前6: \(names.joined(separator: " | "))")
                if items.isEmpty {
                    let head = String(XMLValue.unescape(inner).prefix(300))
                    logd("Browse", "id=\(objectID) 结果为空，原始 XML 头 300 字: \(head)")
                }
            }
            return items
        } catch {
            logd("Browse", "id=\(objectID) ❌ \(error)")
            if !silent { lastError = "Browse \(objectID) 失败: \(error.localizedDescription)" }
            return []
        }
    }

    // MARK: - 分类识别

    private static func isMusicRoot(_ c: MediaItem) -> Bool {
        let t = c.title.lowercased()
        return t == "music" || t.contains("audio") || c.title.contains("音乐")
    }

    private static func match(_ c: MediaItem, keys: [String]) -> Bool {
        let t = c.title.lowercased()
        return keys.contains { t.contains($0) || c.title.contains($0) }
    }

    // MARK: - 加载曲库

    func loadLibrary() async {
        loading = true
        lastError = nil
        defer { loading = false }
        logd("Library", "开始加载。server=\(AppConfig.mediaServerBase) contentDir=\(AppConfig.contentDirControlPath)")

        let root = await browsePage(objectID: "0", filter: "*", startIndex: 0, count: 500, silent: true)
        let rootContainers = root.filter(\.isContainer)
        logd("Library", "根: \(root.count) 项, 容器=\(rootContainers.map(\.title))")

        // 1) 找音乐根
        var scope: [MediaItem]
        if let music = rootContainers.first(where: Self.isMusicRoot) {
            logd("Library", "找到音乐根: \(music.title) id=\(music.id)")
            scope = await browsePage(objectID: music.id, filter: "*", startIndex: 0, count: 500, silent: true).filter(\.isContainer)
            logd("Library", "音乐根下容器: \(scope.map(\.title))")
        } else {
            logd("Library", "⚠️ 根下无音乐容器，直接用根容器")
            scope = rootContainers
        }

        // 2) 取分类容器
        let albumDir = scope.first(where: { Self.match($0, keys: ["album", "专辑"]) && !Self.match($0, keys: ["all"]) })
        let artistDir = scope.first(where: { Self.match($0, keys: ["artist", "艺术家", "歌手"]) && !Self.match($0, keys: ["all"]) })
        let allMusicDir = scope.first(where: { Self.match($0, keys: ["all music", "all songs", "所有歌曲", "全部歌曲", "所有音乐", "all audio"]) })
        logd("Library", "分类: album=\(albumDir?.title ?? "nil") artist=\(artistDir?.title ?? "nil") allMusic=\(allMusicDir?.title ?? "nil")")

        // 3) 分类都没有 → 兜底
        if albumDir == nil && artistDir == nil {
            logd("Library", "⚠️ 未找到分类容器，兜底用当前层容器当专辑")
            albums = scope
            allSongs = root.filter { !$0.isContainer && $0.resURL != nil }
            return
        }

        // 4) 专辑墙
        if let ad = albumDir {
            let list = await browse(objectID: ad.id)
            let containers = list.filter(\.isContainer)
            logd("Library", "专辑容器: \(containers.count) 张 (总 \(list.count) 项)")
            if containers.isEmpty {
                let grouped = Dictionary(grouping: list.filter { $0.resURL != nil }) { $0.album ?? "未知专辑" }
                albums = grouped
                    .filter { !$0.value.isEmpty }
                    .map { (name, tracks) in
                        MediaItem(id: tracks[0].id, title: name, isContainer: true, resURL: nil,
                                  albumArtURI: tracks[0].albumArtURI, artist: tracks[0].artist,
                                  album: nil, duration: nil)
                    }
                    .sorted { $0.title < $1.title }
                for (_, tracks) in grouped { albumTracks[tracks[0].id] = tracks }
                allSongs = list.filter { $0.resURL != nil }
            } else {
                albums = containers
            }
        }

        // 5) 艺术家
        if let ar = artistDir {
            let list = await browse(objectID: ar.id)
            let containers = list.filter(\.isContainer)
            logd("Library", "艺术家容器: \(containers.count) 位")
            if !containers.isEmpty {
                artists = containers
            }
        }

        // 6) 全部歌曲
        if let am = allMusicDir, allSongs.isEmpty {
            allSongs = await browse(objectID: am.id)
        }
        // 艺术家列表兜底（从歌曲元数据聚合）
        if artists.isEmpty && !allSongs.isEmpty {
            var order: [String] = []
            var seen = Set<String>()
            for s in allSongs {
                guard let a = s.artist, !a.isEmpty, seen.insert(a).inserted else { continue }
                order.append(a)
            }
            artists = order.map { name in
                MediaItem(id: "artist:\(name)", title: name, isContainer: true, resURL: nil,
                          albumArtURI: nil, artist: name, album: nil, duration: nil)
            }
        }

        logd("Library", "完成: \(albums.count) 专辑, \(allSongs.count) 歌曲, \(artists.count) 艺术家")
    }

    /// 专辑/艺术家 详情曲目
    func tracks(album: MediaItem) async -> [MediaItem] {
        if album.id.hasPrefix("artist:") {
            let name = String(album.id.dropFirst("artist:".count))
            return allSongs.filter { $0.artist == name }
        }
        if let cached = albumTracks[album.id] { return cached }
        let t = await browse(objectID: album.id)
        if !t.isEmpty { albumTracks[album.id] = t }
        return t
    }

    // MARK: - 搜索

    func search(_ text: String) -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        guard !text.isEmpty else { return ([], [], []) }
        let q = text.lowercased()
        let songs = allSongs.filter { $0.title.lowercased().contains(q) || ($0.artist?.lowercased().contains(q) ?? false) }
        let albums = self.albums.filter { $0.title.lowercased().contains(q) || ($0.artist?.lowercased().contains(q) ?? false) }
        let artists = self.artists.filter { $0.title.lowercased().contains(q) }
        return (songs, albums, artists)
    }
}
