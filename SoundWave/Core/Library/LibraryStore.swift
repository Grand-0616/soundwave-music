import Foundation

/// 曲库：Browse fnos 的 ContentDirectory
/// 层级策略：MiniDLNA 目录树 = 根 → Music/Pictures/Video → 分类(Albums/Artists) → 专辑容器 → 曲目。
/// 递归下钻（限深 5 层）找"叶子容器"（直接包含音频 item 的容器）当专辑；艺术家从曲目元数据聚合。
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var albums: [MediaItem] = []
    @Published var allSongs: [MediaItem] = []
    @Published var artists: [MediaItem] = []
    @Published var loading = false
    @Published var lastError: String?

    /// 专辑 → 曲目 缓存（loadLibrary 下钻时顺便填好，点专辑秒开）
    private var albumTracks: [String: [MediaItem]] = [:]

    private var soap: SoapClient {
        let base = AppConfig.mediaServerBase
        return SoapClient(baseURL: URL(string: base)!)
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

    /// Browse 一个容器（objectID = "0" 为根）
    func browse(objectID: String = "0", filter: String = "*", startIndex: Int = 0, count: Int = 500) async -> [MediaItem] {
        guard !AppConfig.mediaServerBase.isEmpty else { return [] }
        do {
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
            return DIDLParser.items(fromDIDL: XMLValue.unescape(inner))
        } catch {
            lastError = error.localizedDescription
            return []
        }
    }

    // MARK: - 递归下钻

    /// 跳过非音频的顶层容器（MiniDLNA 的 Picture/Video/Browse Folders 等）
    private static func isIrrelevant(_ title: String) -> Bool {
        let t = title.lowercased()
        return t.contains("picture") || t.contains("video")
            || t.contains("browse folders") || t.contains("浏览文件夹")
            || t.contains("all music") || t.contains("all songs") || t.contains("all audio")
            || title.contains("图片") || title.contains("视频")
            || title.contains("照片") || title.contains("所有歌曲") || title.contains("全部歌曲")
            || title.contains("所有音乐")
    }

    /// 加载曲库：从根 BFS 下钻，叶子容器（子项里有曲目的）= 专辑
    func loadLibrary() async {
        loading = true
        defer { loading = false }

        var albumsOut: [MediaItem] = []
        var songsOut: [MediaItem] = []
        var tracksCache: [String: [MediaItem]] = [:]
        var visited = Set<String>()

        // BFS 队列：(容器ID, 深度)；根深度 0
        var queue: [(String, Int)] = [("0", 0)]
        var head = 0
        let maxDepth = 5

        while head < queue.count {
            let (id, depth) = queue[head]; head += 1
            guard !visited.contains(id) else { continue }
            visited.insert(id)

            let children = await browse(objectID: id)
            let items = children.filter { !$0.isContainer && $0.resURL != nil }
            let containers = children.filter(\.isContainer)

            if !items.isEmpty && depth > 0 {
                // 非根的叶子容器：子项直接是曲目 → 这是一张专辑
                let art = items.first?.albumArtURI
                let artistName = items.first?.artist
                let name = items.first?.album ?? albumTitle(for: id, children: children)
                albumsOut.append(MediaItem(id: id, title: name, isContainer: true,
                                          resURL: nil, albumArtURI: art,
                                          artist: artistName, album: nil, duration: nil))
                tracksCache[id] = items
                songsOut.append(contentsOf: items)
            } else if !items.isEmpty && depth == 0 {
                // 根直接平铺歌曲（无专辑结构的服务器）
                songsOut = items
            }

            guard depth < maxDepth else { continue }
            // 继续下钻纯容器目录（Music/分类目录），跳过无关分类
            for c in containers where !Self.isIrrelevant(c.title) {
                queue.append((c.id, depth + 1))
            }
        }

        // 去重（Artists/Genres 等多路径会引到同一专辑）
        var seen = Set<String>()
        let deduped = albumsOut.filter { seen.insert($0.id).inserted }

        albums = deduped
        allSongs = songsOut
        albumTracks = tracksCache

        // 艺术家视图：从曲目元数据聚合
        var order: [String] = []
        var byArtist: [String: Int] = [:]
        for s in songsOut {
            guard let a = s.artist, !a.isEmpty else { continue }
            if byArtist[a] == nil { order.append(a); byArtist[a] = 0 }
            byArtist[a]! += 1
        }
        artists = order.map { name in
            MediaItem(id: "artist:\(name)", title: name, isContainer: true, resURL: nil,
                     albumArtURI: nil, artist: name, album: nil, duration: nil)
        }
    }

    /// 容器没有自带名字时（用 id 层层 Browse 的场景），从子项反推专辑名
    private func albumTitle(for id: String, children: [MediaItem]) -> String {
        if let t = children.first(where: { $0.album?.isEmpty == false })?.album { return t }
        return children.first?.album ?? id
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
