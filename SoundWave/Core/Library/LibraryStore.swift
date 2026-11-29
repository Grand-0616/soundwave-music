import Foundation

/// 曲库：通过适配器层委托给具体服务器（DLNA/Navidrome/Emby）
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

    private var adapter: MusicServerAdapter?

    private init() {}

    /// 切换媒体服务器后调用：清缓存并重载
    func handleServerChanged() {
        albums = []
        allSongs = []
        artists = []
        albumTracks = [:]
        adapter = nil
        Task { await loadLibrary() }
    }

    /// 当前适配器（懒加载，根据 AppConfig 创建）
    private var currentAdapter: MusicServerAdapter? {
        if let adapter { return adapter }
        guard !AppConfig.mediaServerBase.isEmpty else { return nil }
        let kind = ServerKind(rawValue: AppConfig.serverKindRaw) ?? .dlna
        adapter = MusicServerAdapterFactory.make(
            kind: kind,
            baseURL: AppConfig.mediaServerBase,
            user: AppConfig.serverUser,
            pass: AppConfig.serverPass
        )
        return adapter
    }

    // MARK: - 加载曲库

    func loadLibrary() async {
        loading = true
        lastError = nil
        defer { loading = false }

        guard let ad = currentAdapter else {
            logd("Library", "未配置媒体服务器")
            lastError = "未配置媒体服务器，请在设置 → 设备管理中添加"
            return
        }

        logd("Library", "开始加载。type=\(ad.kind.displayName) server=\(ad.baseURL)")
        let data = await ad.loadLibrary()
        albums = data.albums
        artists = data.artists
        allSongs = data.allSongs
        albumTracks = [:]
        logd("Library", "完成: \(albums.count) 专辑, \(allSongs.count) 歌曲, \(artists.count) 艺术家")
    }

    /// 专辑/艺术家 详情曲目
    func tracks(album: MediaItem) async -> [MediaItem] {
        if album.id.hasPrefix("artist:") {
            let name = String(album.id.dropFirst("artist:".count))
            return allSongs.filter { $0.artist == name }
        }
        if let cached = albumTracks[album.id] { return cached }
        guard let ad = currentAdapter else { return [] }
        let t = await ad.tracks(for: album)
        if !t.isEmpty { albumTracks[album.id] = t }
        return t
    }

    // MARK: - 搜索

    func search(_ text: String) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        guard !text.isEmpty else { return ([], [], []) }
        guard let ad = currentAdapter else { return ([], [], []) }
        return await ad.search(text)
    }
}
