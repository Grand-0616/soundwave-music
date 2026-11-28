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
    /// 播放输出：音箱 (DLNA) / 手机
    static var outputRaw: String {
        get { d.string(forKey: "outputRaw") ?? "音箱 (DLNA)" }
        set { d.set(newValue, forKey: "outputRaw") }
    }
}
