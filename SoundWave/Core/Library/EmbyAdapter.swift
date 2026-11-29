import Foundation

/// Emby 适配器：REST API v4.10+
///
/// 认证：POST /Users/AuthenticateByName 获取 AccessToken，后续请求带 X-Emby-Token 头
/// 流地址：/Audio/<itemId>/stream
/// 封面：/Items/<id>/Images/Primary
@MainActor
final class EmbyAdapter: MusicServerAdapter {
    let kind: ServerKind = .emby
    let baseURL: String
    private var token: String?
    private var userId: String?
    private let lock = NSLock()
    private let authUser: String
    private let authPass: String

    init(baseURL: String, user: String = "", pass: String = "") {
        self.baseURL = baseURL
        self.authUser = user
        self.authPass = pass
    }

    // MARK: - 认证

    private func ensureAuth() async -> Bool {
        lock.lock()
        let hasToken = token != nil
        lock.unlock()
        if hasToken { return true }

        guard !authUser.isEmpty, !authPass.isEmpty else {
            logd("Emby", "❌ 未提供用户名密码，无法认证")
            return false
        }

        let urlStr = "\(baseURL)/Users/AuthenticateByName"
        logd("Emby", "登录 \(baseURL)")
        guard let url = URL(string: urlStr) else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("SoundWave", forHTTPHeaderField: "X-Emby-Client")
        req.setValue("soundwave", forHTTPHeaderField: "X-Emby-Device-Id")
        let body = ["Username": authUser, "Pw": authPass]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let accessToken = json["AccessToken"] as? String, !accessToken.isEmpty {
                    lock.lock()
                    token = accessToken
                    if let uid = json["User"] as? [String: Any], let id = uid["Id"] as? String {
                        userId = id
                    }
                    lock.unlock()
                    logd("Emby", "登录成功，获取 Token")
                    return true
                }
            }
            logd("Emby", "❌ 登录失败: \(String(data: data, encoding: .utf8)?.prefix(200) ?? "")")
        } catch {
            logd("Emby", "❌ 登录异常: \(error)")
        }
        return false
    }

    private func authedRequest(_ path: String, method: String = "GET", body: [String: Any]? = nil) async -> [String: Any]? {
        lock.lock()
        let t = token
        lock.unlock()
        guard let t, !t.isEmpty else { return nil }

        let urlStr = "\(baseURL)\(path)"
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(t, forHTTPHeaderField: "X-Emby-Token")
        req.setValue("SoundWave", forHTTPHeaderField: "X-Emby-Client")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch {
            logd("Emby", "❌ \(path) \(error)")
            return nil
        }
    }

    // MARK: - 核心加载

    func loadLibrary() async -> LibraryData {
        var data = LibraryData()
        logd("Emby", "开始加载曲库: \(baseURL)")

        // 先认证
        if !(await ensureAuth()) {
            logd("Emby", "❌ 认证失败，无法加载曲库")
            return data
        }

        // 1) 专辑列表
        let albums = await getItems(path: "/Users/\(userId ?? "Public")/Items/Albums", limit: 200)
        data.albums = albums
        logd("Emby", "专辑: \(albums.count) 张")

        // 2) 艺术家列表
        let artists = await getItems(path: "/Users/\(userId ?? "Public")/Items/Artists", limit: 200)
        data.artists = artists
        logd("Emby", "艺术家: \(artists.count) 位")

        // 3) 全部歌曲
        let songs = await getItems(path: "/Users/\(userId ?? "Public")/Items/Audio", limit: 2000)
        data.allSongs = songs
        logd("Emby", "歌曲: \(songs.count) 首")

        logd("Emby", "完成: \(data.albums.count) 专辑, \(data.allSongs.count) 歌曲, \(data.artists.count) 艺术家")
        return data
    }

    func tracks(for container: MediaItem) async -> [MediaItem] {
        if container.id.hasPrefix("artist:") {
            let name = String(container.id.dropFirst("artist:".count))
            return await getItems(path: "/Users/\(userId ?? "Public")/Items/Audio?ArtistIds=\(container.id)", limit: 500)
        }
        // 专辑详情
        let resp = await authedRequest("/Users/\(userId ?? "Public")/Items/Albums/\(container.id)?Fields=MediaSources,Chapters")
        guard let resp else { return [] }
        guard let items = resp["Items"] as? [[String: Any]] else { return [] }
        return items.map { mapSong($0) }
    }

    func search(_ text: String) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        var songs: [MediaItem] = []
        var albums: [MediaItem] = []
        var artists: [MediaItem] = []
        if text.isEmpty { return (songs, albums, artists) }

        let path = "/Users/\(userId ?? "Public")/Items?SearchTerm=\(text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text)&Limit=50&IncludeItemTypes=Audio,MusicAlbum,MusicArtist"
        let resp = await authedRequest(path)
        guard let resp else { return (songs, albums, artists) }
        guard let items = resp["Items"] as? [[String: Any]] else { return (songs, albums, artists) }
        for item in items {
            let type = item["Type"] as? String ?? ""
            if type == "Audio" { songs.append(mapSong(item)) }
            else if type == "MusicAlbum" { albums.append(mapAlbum(item)) }
            else if type == "MusicArtist" {
                let id = item["Id"] as? String ?? ""
                let name = item["Name"] as? String ?? ""
                artists.append(MediaItem(id: "artist:\(name)", title: name, isContainer: true, resURL: nil,
                                         albumArtURI: nil, artist: name, album: nil, duration: nil))
            }
        }
        return (songs, albums, artists)
    }

    // MARK: - 辅助

    private func getItems(path: String, limit: Int) async -> [MediaItem] {
        let resp = await authedRequest("\(path)?Limit=\(limit)&Fields=PrimaryImageAspectRatio")
        guard let resp else { return [] }
        guard let items = resp["Items"] as? [[String: Any]] else { return [] }
        return items.map { mapSongOrAlbum($0) }
    }

    private func mapSongOrAlbum(_ dict: [String: Any]) -> MediaItem {
        let type = dict["Type"] as? String ?? ""
        if type == "MusicAlbum" || type == "MusicArtist" {
            return mapAlbum(dict)
        }
        return mapSong(dict)
    }

    private func mapAlbum(_ dict: [String: Any]) -> MediaItem {
        let id = dict["Id"] as? String ?? ""
        let title = dict["Name"] as? String ?? ""
        let artist = dict["Artist"] as? String ?? ""
        let coverID = dict["Id"] as? String ?? ""
        let coverURL = "\(baseURL)/Items/\(coverID)/Images/Primary"
        return MediaItem(id: id, title: title, isContainer: true, resURL: nil,
                         albumArtURI: coverURL, artist: artist, album: nil, duration: nil)
    }

    private func formatDuration(_ sec: Int) -> String {
        let m = sec / 60
        let s = sec % 60
        return "\(m):\(String(format: "%02d", s))"
    }

    private func mapSong(_ dict: [String: Any]) -> MediaItem {
        let id = dict["Id"] as? String ?? ""
        let title = dict["Name"] as? String ?? ""
        let artist = dict["Artist"] as? String ?? ""
        let album = dict["Album"] as? String ?? ""
        let durationSec = (dict["RunTimeTicks"] as? Int64).map { Int($0 / 10_000_000) }
        let duration = durationSec.map { formatDuration($0) }
        let coverID = dict["Id"] as? String ?? ""
        let coverURL = "\(baseURL)/Items/\(coverID)/Images/Primary"
        let streamURL = "\(baseURL)/Audio/\(id)/stream?Static=true"
        return MediaItem(id: id, title: title, isContainer: false, resURL: streamURL,
                         albumArtURI: coverURL, artist: artist, album: album, duration: duration)
    }
}
