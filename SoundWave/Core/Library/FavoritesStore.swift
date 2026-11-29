import Foundation

/// 收藏 / 播放历史 / 自建歌单 / 搜索历史（全部本地 UserDefaults 持久化）
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    struct Playlist: Identifiable, Codable {
        let id: String
        var name: String
        var itemIDs: [String]
    }

    @Published private(set) var favoriteSongIDs: [String] = []
    @Published private(set) var favoriteAlbumIDs: [String] = []
    @Published private(set) var history: [MediaItem] = []        // 最近在前，最多 500
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var searchHistory: [String] = []     // 最近在前，最多 30

    private let d = UserDefaults.standard

    private init() {
        favoriteSongIDs = load(key: "fav.songs", type: [String].self) ?? []
        favoriteAlbumIDs = load(key: "fav.albums", type: [String].self) ?? []
        history = load(key: "fav.history", type: [MediaItem].self) ?? []
        playlists = load(key: "fav.playlists", type: [Playlist].self) ?? []
        searchHistory = load(key: "fav.search", type: [String].self) ?? []
    }

    private func save(_ v: some Encodable, key: String) {
        if let data = try? JSONEncoder().encode(v) { d.set(data, forKey: key) }
    }
    private func load<T: Decodable>(key: String, type: T.Type) -> T? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private func commit() {
        save(favoriteSongIDs, key: "fav.songs")
        save(favoriteAlbumIDs, key: "fav.albums")
        save(history, key: "fav.history")
        save(playlists, key: "fav.playlists")
        save(searchHistory, key: "fav.search")
        objectWillChange.send()
    }

    // MARK: - 收藏歌曲

    var isFavoriteSong: (MediaItem) -> Bool { { self.ids.contains($0.id) } }
    private var ids: [String] { favoriteSongIDs }

    func toggleFavoriteSong(_ item: MediaItem) {
        if favoriteSongIDs.contains(item.id) {
            favoriteSongIDs.removeAll { $0 == item.id }
        } else {
            favoriteSongIDs.insert(item.id, at: 0)
        }
        commit()
    }

    func favoriteSongs(in pool: [MediaItem]) -> [MediaItem] {
        pool.filter { favoriteSongIDs.contains($0.id) }
    }

    // MARK: - 收藏专辑

    func toggleFavoriteAlbum(_ item: MediaItem) {
        if favoriteAlbumIDs.contains(item.id) {
            favoriteAlbumIDs.removeAll { $0 == item.id }
        } else {
            favoriteAlbumIDs.insert(item.id, at: 0)
        }
        commit()
    }
    func isFavoriteAlbum(_ id: String) -> Bool { favoriteAlbumIDs.contains(id) }
    func favoriteAlbums(in pool: [MediaItem]) -> [MediaItem] {
        pool.filter { favoriteAlbumIDs.contains($0.id) }
    }

    // MARK: - 播放历史

    func recordHistory(_ item: MediaItem) {
        history.removeAll { $0.id == item.id }
        history.insert(item, at: 0)
        if history.count > 500 { history.removeLast(history.count - 500) }
        commit()
    }
    func clearHistory() { history.removeAll(); commit() }

    // MARK: - 歌单

    func createPlaylist(name: String) -> Playlist {
        let p = Playlist(id: "pl.\(UUID().uuidString)", name: name, itemIDs: [])
        playlists.insert(p, at: 0)
        commit()
        return p
    }

    func addToPlaylist(_ pl: Playlist, itemID: String) {
        guard let i = playlists.firstIndex(where: { $0.id == pl.id }) else { return }
        if !playlists[i].itemIDs.contains(itemID) { playlists[i].itemIDs.append(itemID) }
        commit()
    }

    func removeFromPlaylist(_ pl: Playlist, itemID: String) {
        guard let i = playlists.firstIndex(where: { $0.id == pl.id }) else { return }
        playlists[i].itemIDs.removeAll { $0 == itemID }
        commit()
    }

    func deletePlaylist(_ pl: Playlist) {
        playlists.removeAll { $0.id == pl.id }
        commit()
    }

    func renamePlaylist(_ pl: Playlist, name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == pl.id }) else { return }
        playlists[i].name = name
        commit()
    }

    func itemsOf(_ pl: Playlist, in pool: [MediaItem]) -> [MediaItem] {
        pl.itemIDs.compactMap { id in pool.first { $0.id == id } }
    }

    // MARK: - 搜索历史

    func recordSearch(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchHistory.removeAll { $0.lowercased() == q.lowercased() }
        searchHistory.insert(q, at: 0)
        if searchHistory.count > 30 { searchHistory.removeLast(searchHistory.count - 30) }
        commit()
    }
    func clearSearchHistory() { searchHistory.removeAll(); commit() }
}
