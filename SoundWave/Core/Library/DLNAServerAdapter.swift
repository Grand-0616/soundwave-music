import Foundation

/// DLNA/UPnP 适配器：封装 SoapClient + DIDLParser，逻辑同现有 LibraryStore
@MainActor
final class DLNAServerAdapter: MusicServerAdapter {
    let kind: ServerKind = .dlna
    let baseURL: String

    private let soap: SoapClient

    init(baseURL: String) {
        self.baseURL = baseURL
        let url = URL(string: baseURL) ?? URL(string: "http://localhost")!
        self.soap = SoapClient(baseURL: url)
    }

    func loadLibrary() async -> LibraryData {
        var data = LibraryData()
        logd("DLNA", "开始加载曲库: \(baseURL)")

        // 1) Browse 根
        let root = await browsePage(objectID: "0", silent: true)
        let rootContainers = root.filter(\.isContainer)
        logd("DLNA", "根: \(root.count) 项, 容器=\(rootContainers.map(\.title))")

        // 2) 找音乐根
        var scope: [MediaItem]
        if let music = rootContainers.first(where: { $0.title.lowercased() == "music" || $0.title.contains("音乐") || $0.title.lowercased().contains("audio") }) {
            logd("DLNA", "找到音乐根: \(music.title) id=\(music.id)")
            scope = await browsePage(objectID: music.id, silent: true).filter(\.isContainer)
            logd("DLNA", "音乐根下容器: \(scope.map(\.title))")
        } else {
            logd("DLNA", "⚠️ 根下无音乐容器，用根容器")
            scope = rootContainers
        }

        // 3) 取分类容器
        let match = { (c: MediaItem, keys: [String]) -> Bool in
            let t = c.title.lowercased()
            return keys.contains { t.contains($0) || c.title.contains($0) }
        }
        let albumDir = scope.first(where: { match($0, keys: ["album", "专辑"]) && !match($0, keys: ["all"]) })
        let artistDir = scope.first(where: { match($0, keys: ["artist", "艺术家", "歌手"]) && !match($0, keys: ["all"]) })
        let allMusicDir = scope.first(where: { match($0, keys: ["all music", "all songs", "所有歌曲", "全部歌曲", "所有音乐", "all audio"]) })
        logd("DLNA", "分类: album=\(albumDir?.title ?? "nil") artist=\(artistDir?.title ?? "nil") allMusic=\(allMusicDir?.title ?? "nil")")

        // 4) 兜底
        if albumDir == nil && artistDir == nil {
            logd("DLNA", "⚠️ 未找到分类容器，兜底用当前层容器")
            data.albums = scope
            data.allSongs = root.filter { !$0.isContainer && $0.resURL != nil }
            return data
        }

        // 5) 专辑墙
        if let ad = albumDir {
            let list = await browse(objectID: ad.id)
            let containers = list.filter(\.isContainer)
            logd("DLNA", "专辑容器: \(containers.count) 张")
            if containers.isEmpty {
                let grouped = Dictionary(grouping: list.filter { $0.resURL != nil }) { $0.album ?? "未知专辑" }
                data.albums = grouped
                    .filter { !$0.value.isEmpty }
                    .map { (name, tracks) in
                        MediaItem(id: tracks[0].id, title: name, isContainer: true, resURL: nil,
                                  albumArtURI: tracks[0].albumArtURI, artist: tracks[0].artist,
                                  album: nil, duration: nil)
                    }
                    .sorted { $0.title < $1.title }
                data.allSongs = list.filter { $0.resURL != nil }
            } else {
                data.albums = containers
            }
        }

        // 6) 艺术家
        if let ar = artistDir {
            let list = await browse(objectID: ar.id)
            let containers = list.filter(\.isContainer)
            logd("DLNA", "艺术家容器: \(containers.count) 位")
            if !containers.isEmpty { data.artists = containers }
        }

        // 7) 全部歌曲
        if let am = allMusicDir, data.allSongs.isEmpty {
            data.allSongs = await browse(objectID: am.id)
        }
        // 艺术家兜底
        if data.artists.isEmpty && !data.allSongs.isEmpty {
            var order: [String] = []
            var seen = Set<String>()
            for s in data.allSongs {
                guard let a = s.artist, !a.isEmpty, seen.insert(a).inserted else { continue }
                order.append(a)
            }
            data.artists = order.map { name in
                MediaItem(id: "artist:\(name)", title: name, isContainer: true, resURL: nil,
                          albumArtURI: nil, artist: name, album: nil, duration: nil)
            }
        }

        logd("DLNA", "完成: \(data.albums.count) 专辑, \(data.allSongs.count) 歌曲, \(data.artists.count) 艺术家")
        return data
    }

    func tracks(for container: MediaItem) async -> [MediaItem] {
        if container.id.hasPrefix("artist:") {
            // DLNA 不预存 allSongs，需要重新加载——简化处理：返回空，由上层聚合
            return []
        }
        return await browse(objectID: container.id)
    }

    func search(_ text: String) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        // DLNA 本地搜索由 LibraryStore 在加载后过滤，适配器层只做空搜索占位
        return ([], [], [])
    }

    // MARK: - Browse

    private func browse(objectID: String, filter: String = "*", startIndex: Int = 0, count: Int = 500) async -> [MediaItem] {
        var out: [MediaItem] = []
        var offset = startIndex
        let page = count
        repeat {
            guard offset < 100_000 else { break }
            let batch = await browsePage(objectID: objectID, filter: filter, startIndex: offset, count: page, silent: false)
            out.append(contentsOf: batch)
            if batch.isEmpty { break }
            offset += batch.count
            if batch.count < page { break }
        } while true
        return out
    }

    private func browsePage(objectID: String, filter: String = "*", startIndex: Int = 0, count: Int = 500, silent: Bool) async -> [MediaItem] {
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
            let items = DIDLParser.items(fromDIDL: XMLValue.unescape(inner))
            if !silent {
                let names = items.prefix(6).map { ($0.isContainer ? "📁" : "🎵") + $0.title }
                logd("Browse", "id=\(objectID) OK: \(items.count) 项 前6: \(names.joined(separator: " | "))")
            }
            return items
        } catch {
            logd("Browse", "id=\(objectID) ❌ \(error)")
            if !silent { AppLog.shared.log("Browse", "\(objectID) ❌ \(error)") }
            return []
        }
    }
}
