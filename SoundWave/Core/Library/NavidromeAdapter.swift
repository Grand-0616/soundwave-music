import Foundation

/// Navidrome 适配器：Subsonic API v1.16.1
///
/// 认证：URL 参数 u=用户名&p=密码，或 GET /rest/ping.view 验证
/// 流地址：/rest/stream.view?u=..&p=..&id=<songID>
/// 封面：/rest/getCoverArt.view?u=..&p=..&id=<albumArtID>
@MainActor
final class NavidromeAdapter: MusicServerAdapter {
    let kind: ServerKind = .navidrome
    let baseURL: String
    private let user: String
    private let pass: String

    init(baseURL: String, user: String, pass: String) {
        self.baseURL = baseURL
        self.user = user
        self.pass = pass
    }

    // MARK: - 核心加载

    func loadLibrary() async -> LibraryData {
        var data = LibraryData()
        logd("Navidrome", "开始加载曲库: \(baseURL)")

        // 1) 专辑列表
        let albums = await getAlbumList(type: "album", size: 500)
        data.albums = albums
        logd("Navidrome", "专辑: \(albums.count) 张")

        // 2) 艺术家列表
        let artists = await getArtistList(size: 500)
        data.artists = artists
        logd("Navidrome", "艺术家: \(artists.count) 位")

        // 3) 全部歌曲（逐专辑取曲目）
        var allSongs: [MediaItem] = []
        for album in albums.prefix(50) {
            let tracks = await getAlbumTracks(albumID: album.id)
            allSongs.append(contentsOf: tracks)
            if allSongs.count >= 2000 { break }
        }
        // 兜底：如果专辑数 > 50，用 search 补
        if allSongs.count < 50 {
            let all = await searchSongs(query: "", size: 2000)
            allSongs.append(contentsOf: all)
        }
        data.allSongs = allSongs
        logd("Navidrome", "完成: \(data.albums.count) 专辑, \(data.allSongs.count) 歌曲, \(data.artists.count) 艺术家")
        return data
    }

    func tracks(for container: MediaItem) async -> [MediaItem] {
        if container.id.hasPrefix("artist:") {
            // 艺术家详情：从 allSongs 聚合
            let name = String(container.id.dropFirst("artist:".count))
            return await allSongsForArtist(name: name)
        }
        return await getAlbumTracks(albumID: container.id)
    }

    func search(_ text: String) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        var songs: [MediaItem] = []
        var albums: [MediaItem] = []
        var artists: [MediaItem] = []

        if !text.isEmpty {
            let result = await callSearch(query: text, songCount: 50, albumCount: 20, artistCount: 20)
            songs = result.songs
            albums = result.albums
            artists = result.artists
        }
        return (songs, albums, artists)
    }

    // MARK: - Subsonic API

    private func api(_ path: String, extra: [String: String] = [:]) async -> [String: Any]? {
        var params: [String: String] = [
            "u": user,
            "p": pass,
            "v": "1.16.1",
            "c": "sw",
            "f": "json"
        ]
        params.merge(extra) { _, new in new }
        var qp = params.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }.joined(separator: "&")
        let urlStr = "\(baseURL)/rest/\(path)\(path.contains("?") ? "&" : "?")\(qp)"
        logd("Navidrome", "GET \(urlStr.prefix(120))")
        guard let url = URL(string: urlStr) else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let resp = json?["subsonic-response"] as? [String: Any] else { return nil }
            let status = resp["status"] as? String ?? "unknown"
            if status != "ok" {
                logd("Navidrome", "❌ \(path) status=\(status) \(resp["error"] as? String ?? "")")
                return nil
            }
            return resp
        } catch {
            logd("Navidrome", "❌ \(path) \(error)")
            return nil
        }
    }

    private func getAlbumList(type: String, size: Int) async -> [MediaItem] {
        let resp = await api("getAlbumList.view", extra: ["type": type, "size": "\(size)"])
        guard let resp else { return [] }
        guard let albumList = resp["albumList"] as? [String: Any],
              let albums = albumList["album"] as? [[String: Any]] else { return [] }
        return albums.map { mapAlbum($0) }
    }

    private func getArtistList(size: Int) async -> [MediaItem] {
        let resp = await api("getArtistList.view", extra: ["size": "\(size)"])
        guard let resp else { return [] }
        guard let artistList = resp["artistList"] as? [String: Any],
              let artists = artistList["artist"] as? [[String: Any]] else { return [] }
        return artists.map {
            let id = $0["id"] as? String ?? ""
            let name = $0["name"] as? String ?? $0["artist"] as? String ?? ""
            return MediaItem(id: id, title: name, isContainer: true, resURL: nil,
                             albumArtURI: nil, artist: name, album: nil, duration: nil)
        }
    }

    private func getAlbumTracks(albumID: String) async -> [MediaItem] {
        let resp = await api("getAlbum.view", extra: ["id": albumID])
        guard let resp else { return [] }
        guard let album = resp["album"] as? [String: Any],
              let songs = album["song"] as? [[String: Any]] else { return [] }
        return songs.map { mapSong($0) }
    }

    private func callSearch(query: String, songCount: Int, albumCount: Int, artistCount: Int) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        let resp = await api("search.view", extra: [
            "query": query,
            "songCount": "\(songCount)",
            "albumCount": "\(albumCount)",
            "artistCount": "\(artistCount)"
        ])
        guard let resp else { return ([], [], []) }
        var songs: [MediaItem] = []
        var albums: [MediaItem] = []
        var artists: [MediaItem] = []
        if let sr = resp["searchResult"] as? [String: Any] {
            if let list = sr["song"] as? [[String: Any]] { songs = list.map { mapSong($0) } }
            if let list = sr["album"] as? [[String: Any]] { albums = list.map { mapAlbum($0) } }
            if let list = sr["artist"] as? [[String: Any]] {
                artists = list.map {
                    let id = $0["id"] as? String ?? ""
                    let name = $0["name"] as? String ?? ""
                    return MediaItem(id: "artist:\(name)", title: name, isContainer: true, resURL: nil,
                                     albumArtURI: nil, artist: name, album: nil, duration: nil)
                }
            }
        }
        return (songs, albums, artists)
    }

    private func searchSongs(query: String, size: Int) async -> [MediaItem] {
        let (songs, _, _) = await callSearch(query: query, songCount: size, albumCount: 0, artistCount: 0)
        return songs
    }

    private func allSongsForArtist(name: String) async -> [MediaItem] {
        // 通过 search 按艺术家名过滤
        let (songs, _, _) = await callSearch(query: name, songCount: 500, albumCount: 0, artistCount: 0)
        return songs.filter { ($0.artist ?? "").caseInsensitiveCompare(name) == .orderedSame }
    }

    // MARK: - 映射

    private func mapAlbum(_ dict: [String: Any]) -> MediaItem {
        let id = dict["id"] as? String ?? ""
        let title = dict["title"] as? String ?? ""
        let artist = dict["artist"] as? String ?? ""
        let coverID = dict["coverArt"] as? String ?? ""
        var coverURL: String?
        if !coverID.isEmpty {
            coverURL = "\(baseURL)/rest/getCoverArt.view?u=\(user)&p=\(pass)&id=\(coverID)"
        }
        return MediaItem(id: id, title: title, isContainer: true, resURL: nil,
                         albumArtURI: coverURL, artist: artist, album: nil, duration: nil)
    }

    private func formatDuration(_ sec: Int) -> String {
        let m = sec / 60
        let s = sec % 60
        return "\(m):\(String(format: "%02d", s))"
    }

    private func mapSong(_ dict: [String: Any]) -> MediaItem {
        let id = dict["id"] as? String ?? ""
        let title = dict["title"] as? String ?? ""
        let artist = dict["artist"] as? String ?? ""
        let album = dict["album"] as? String ?? ""
        let durationSec = dict["duration"] as? Int
        let duration = durationSec.map { formatDuration($0) }
        let coverID = dict["coverArt"] as? String ?? ""
        var coverURL: String?
        if !coverID.isEmpty {
            coverURL = "\(baseURL)/rest/getCoverArt.view?u=\(user)&p=\(pass)&id=\(coverID)"
        }
        let streamURL = "\(baseURL)/rest/stream.view?u=\(user)&p=\(pass)&id=\(id)"
        return MediaItem(id: id, title: title, isContainer: false, resURL: streamURL,
                         albumArtURI: coverURL, artist: artist, album: album, duration: duration)
    }
}
