import Foundation

/// 曲库：Browse fnos 的 ContentDirectory
/// MiniDLNA 结构：根 → Music → Album/Artist/All Music 分类 → 内容。
/// 策略：先找"音乐"容器，再取其下的 Album/Artist/All Music 分类，各一次 Browse 搞定。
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

    /// Browse 一个容器（objectID = "0" 为根），自动分页拉全
    func browse(objectID: String = "0", filter: String = "*", startIndex: Int = 0, count: Int = 500) async -> [MediaItem] {
        guard !AppConfig.mediaServerBase.isEmpty else { return [] }
        var out: [MediaItem] = []
        var offset = startIndex
        let page = count
        repeat {
            let batch = await browsePage(objectID: objectID, filter: filter, startIndex: offset, count: page)
            out.append(contentsOf: batch)
            offset += batch.count
            if batch.count < page { break }
        } while true
        return out
    }

    private func browsePage(objectID: String, filter: String, startIndex: Int, count: Int) async -> [MediaItem] {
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

    // MARK: - 分类识别

    private static func isMusicRoot(_ c: MediaItem) -> Bool {
        let t = c.title.lowercased()
        return t == "music" || t.contains("audio") || c.title.contains("音乐")
    }

    /// 命名分类匹配
    private static func match(_ c: MediaItem, keys: [String]) -> Bool {
        let t = c.title.lowercased()
        return keys.contains { t.contains($0) || c.title.contains($0) }
    }

    // MARK: - 加载曲库

    func loadLibrary() async {
        loading = true
        defer { loading = false }

        let root = await browsePage(objectID: "0", filter: "*", startIndex: 0, count: 500)
        let rootContainers = root.filter(\.isContainer)

        // 1) 找音乐根（MiniDLNA: "Music"；也有服务器直接在根放 Album/Artist）
        var scope: [MediaItem]
        if let music = rootContainers.first(where: Self.isMusicRoot) {
            scope = await browsePage(objectID: music.id, filter: "*", startIndex: 0, count: 500).filter(\.isContainer)
        } else {
            scope = rootContainers
        }

        // 2) 取分类容器
        var albumDir = scope.first(where: { Self.match($0, keys: ["album", "专辑"]) && !Self.match($0, keys: ["all"]) })
        var artistDir = scope.first(where: { Self.match($0, keys: ["artist", "艺术家", "歌手"]) && !Self.match($0, keys: ["all"]) })
        let allMusicDir = scope.first(where: { Self.match($0, keys: ["all music", "all songs", "所有歌曲", "全部歌曲", "所有音乐", "all audio"]) })

        // 3) 分类都没有 → 兜底：把 scope 容器本身当专辑（老行为）
        if albumDir == nil && artistDir == nil {
            albums = scope
            allSongs = root.filter { !$0.isContainer && $0.resURL != nil }
            return
        }

        // 4) 专辑墙
        if let ad = albumDir {
            let list = await browse(objectID: ad.id)
            // 列表项应是容器（专辑）；若服务器平铺歌曲则按 album 元数据归组
            let containers = list.filter(\.isContainer)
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
                for (name, tracks) in grouped { albumTracks[name] = tracks }
                allSongs = list.filter { $0.resURL != nil }
            } else {
                albums = containers
                allSongs = []
            }
        }

        // 5) 艺术家
        if let ar = artistDir {
            let list = await browse(objectID: ar.id)
            let containers = list.filter(\.isContainer)
            if !containers.isEmpty {
                artists = containers
            } else if allSongs.isEmpty == false {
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
        } else if allSongs.isEmpty == false {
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

        // 6) 全部歌曲（分页拉全，供歌曲页/搜索用）
        if let am = allMusicDir, allSongs.isEmpty {
            allSongs = await browse(objectID: am.id)
        }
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
