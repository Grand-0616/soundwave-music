import Foundation

/// 曲库：Browse fnos 的 ContentDirectory
/// 层级策略：直接从根 Browse，容器展开为专辑/艺术家视图；封面墙 = 顶层容器里的 album class 容器
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published var albums: [MediaItem] = []
    @Published var allSongs: [MediaItem] = []
    @Published var artists: [MediaItem] = []
    @Published var loading = false
    @Published var lastError: String?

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

    /// 加载首页：顶层容器（多为按专辑/艺术家分类的根结构，fnos 会返回目录树）
    func loadLibrary() async {
        loading = true
        defer { loading = false }
        let root = await browse(objectID: "0")
        // fnos 的 DLNA 根目录通常直接给分类容器（专辑/艺术家/流派/文件夹）或专辑容器
        let containers = root.filter(\.isContainer)
        let songs = root.filter { !$0.isContainer }
        if !containers.isEmpty {
            // 尝试取第一个像"专辑"分类的容器；否则用全部顶层容器当专辑墙
            if let albumsDir = containers.first(where: { $0.title.contains("专辑") || $0.title.lowercased().contains("album") }) {
                albums = await browse(objectID: albumsDir.id)
                if let artistsDir = containers.first(where: { $0.title.contains("艺术家") || $0.title.lowercased().contains("artist") }) {
                    artists = await browse(objectID: artistsDir.id)
                }
            } else {
                albums = containers
            }
        }
        allSongs = songs
    }

    /// 专辑详情：Browse 专辑容器拿曲目
    func tracks(album: MediaItem) async -> [MediaItem] {
        await browse(objectID: album.id)
    }

    // MARK: - 搜索（本地过滤为主，命中面小；大库可后续换 ContentDirectory Search action）

    func search(_ text: String) -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        guard !text.isEmpty else { return ([], [], []) }
        let q = text.lowercased()
        let songs = allSongs.filter { $0.title.lowercased().contains(q) || ($0.artist?.lowercased().contains(q) ?? false) }
        let albums = self.albums.filter { $0.title.lowercased().contains(q) || ($0.artist?.lowercased().contains(q) ?? false) }
        let artists = self.artists.filter { $0.title.lowercased().contains(q) }
        return (songs, albums, artists)
    }
}
