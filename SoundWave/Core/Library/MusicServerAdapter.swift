import Foundation

/// 音乐服务器类型
enum ServerKind: String, Codable, CaseIterable {
    case dlna
    case navidrome
    case emby

    var displayName: String {
        switch self {
        case .dlna: return "DLNA/UPnP"
        case .navidrome: return "Navidrome"
        case .emby: return "Emby"
        }
    }
}

/// 适配器加载的曲库数据
struct LibraryData {
    var albums: [MediaItem] = []
    var artists: [MediaItem] = []
    var allSongs: [MediaItem] = []
}

/// 曲库适配器协议：屏蔽不同服务器的协议差异
///
/// `MediaItem.resURL` 统一为可直接播放的流地址（DLNA=直链，
/// Navidrome=stream.view URL，Emby=Audio/stream URL），
/// `albumArtURI` 统一为封面图地址。
protocol MusicServerAdapter: AnyObject {
    var kind: ServerKind { get }
    var baseURL: String { get }

    /// 加载曲库：专辑、艺术家、全部歌曲
    func loadLibrary() async -> LibraryData

    /// 获取专辑/艺术家的曲目列表
    func tracks(for container: MediaItem) async -> [MediaItem]

    /// 搜索
    func search(_ text: String) async -> (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem])
}

/// 根据 AppConfig 创建当前适配器
@MainActor
enum MusicServerAdapterFactory {
    static func make(kind: ServerKind, baseURL: String, user: String = "", pass: String = "") -> MusicServerAdapter? {
        switch kind {
        case .dlna:
            return DLNAServerAdapter(baseURL: baseURL)
        case .navidrome:
            return NavidromeAdapter(baseURL: baseURL, user: user, pass: pass)
        case .emby:
            return EmbyAdapter(baseURL: baseURL, user: user, pass: pass)
        }
    }
}
