import Foundation

/// 全局配置：默认设备地址（可在设置页覆盖，存 UserDefaults）
enum AppConfig {
    private static let d = UserDefaults.standard

    /// 华为 Sound 渲染器地址（不含 http://）
    static var rendererHost: String {
        get { d.string(forKey: "rendererHost") ?? "192.168.50.209" }
        set { d.set(newValue, forKey: "rendererHost") }
    }
    static var rendererPort: Int {
        get { d.object(forKey: "rendererPort") as? Int ?? 49494 }
        set { d.set(newValue, forKey: "rendererPort") }
    }
    /// NAS ContentDirectory 基地址（含 http://，如 http://192.168.50.20:8200）
    static var mediaServerBase: String {
        get { d.string(forKey: "mediaServerBase") ?? "" }
        set { d.set(newValue, forKey: "mediaServerBase") }
    }
    /// NAS 上 ContentDirectory 服务的 controlURL 路径
    static var contentDirControlPath: String {
        get { d.string(forKey: "contentDirControlPath") ?? "/upnp/control/ContentDirectory" }
        set { d.set(newValue, forKey: "contentDirControlPath") }
    }
    /// 服务器类型：dlna / navidrome / emby
    static var serverKindRaw: String {
        get { d.string(forKey: "serverKindRaw") ?? "dlna" }
        set { d.set(newValue, forKey: "serverKindRaw") }
    }
    /// 服务器用户名（Navidrome/Emby 需要）
    static var serverUser: String {
        get { d.string(forKey: "serverUser") ?? "" }
        set { d.set(newValue, forKey: "serverUser") }
    }
    /// 服务器密码（Navidrome/Emby 需要）
    static var serverPass: String {
        get { d.string(forKey: "serverPass") ?? "" }
        set { d.set(newValue, forKey: "serverPass") }
    }
    /// 播放输出：音箱 (DLNA) / 手机
    static var outputRaw: String {
        get { d.string(forKey: "outputRaw") ?? "音箱 (DLNA)" }
        set { d.set(newValue, forKey: "outputRaw") }
    }
    /// 循环模式：不循环/列表循环/单曲循环
    static var repeatRaw: String {
        get { d.string(forKey: "repeatRaw") ?? "不循环" }
        set { d.set(newValue, forKey: "repeatRaw") }
    }
    /// 随机模式：顺序播放/随机播放
    static var shuffleRaw: String {
        get { d.string(forKey: "shuffleRaw") ?? "顺序播放" }
        set { d.set(newValue, forKey: "shuffleRaw") }
    }
    /// 播放速度（倍速）
    static var speedRaw: String {
        get { d.string(forKey: "speedRaw") ?? "1.0" }
        set { d.set(newValue, forKey: "speedRaw") }
    }
    /// 静音
    static var mutedRaw: String {
        get { d.string(forKey: "mutedRaw") ?? "0" }
        set { d.set(newValue, forKey: "mutedRaw") }
    }
}
