import Foundation
import Combine

/// UPnP 设备（音箱渲染器 / 媒体服务器）
struct UPnPDevice: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case renderer, server }

    var id: String { "\(kind.rawValue):\(host):\(port)" }
    var name: String
    var host: String
    var port: Int
    var kind: Kind
    /// 渲染器：AVTransport / RenderingControl controlURL 路径
    var avTransportPath: String?
    var renderingControlPath: String?
    /// 服务器：ContentDirectory controlURL 路径
    var contentDirPath: String?
    /// 服务器类型：dlna / navidrome / emby（仅 server 有效）
    var serverKind: ServerKind?
    /// 服务器凭据（Navidrome/Emby 需要）
    var serverUser: String?
    var serverPass: String?
    /// 最近一次扫描是否在线（扫描时更新）
    var isOnline: Bool = false
}

/// 设备仓库：自动发现 + 手动添加 + 选中设备持久化（写回 AppConfig）
@MainActor
final class DeviceStore: ObservableObject {
    static let shared = DeviceStore()

    @Published var renderers: [UPnPDevice] = []
    @Published var servers: [UPnPDevice] = []
    @Published var scanning = false
    @Published var lastScanSummary: String?
    @Published var selectedRendererID: String? {
        didSet { persistSelection() }
    }
    @Published var selectedServerID: String? {
        didSet { persistSelection() }
    }

    private let d = UserDefaults.standard
    private var loaded = false

    var selectedRenderer: UPnPDevice? {
        renderers.first { $0.id == selectedRendererID }
    }
    var selectedServer: UPnPDevice? {
        servers.first { $0.id == selectedServerID }
    }

    private init() {
        load()
        // 若无选中项但列表非空，默认选第一个
        if selectedRendererID == nil, let r = renderers.first { selectedRendererID = r.id }
        if selectedServerID == nil, let s = servers.first { selectedServerID = s.id }
        applyToAppConfig()
    }

    // MARK: - 持久化

    private func save() {
        let enc = JSONEncoder()
        if let r = try? enc.encode(renderers) { d.set(r, forKey: "upnp.renderers") }
        if let s = try? enc.encode(servers) { d.set(s, forKey: "upnp.servers") }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let dec = JSONDecoder()
        renderers = (try? dec.decode([UPnPDevice].self, from: d.data(forKey: "upnp.renderers") ?? Data())) ?? []
        servers = (try? dec.decode([UPnPDevice].self, from: d.data(forKey: "upnp.servers") ?? Data())) ?? []
        selectedRendererID = d.string(forKey: "upnp.selRenderer")
        selectedServerID = d.string(forKey: "upnp.selServer")

        // 首次使用：把现有 AppConfig 手填值折算成设备
        if renderers.isEmpty, !AppConfig.rendererHost.isEmpty {
            let fallback = UPnPDevice(
                name: "我的音箱", host: AppConfig.rendererHost, port: AppConfig.rendererPort,
                kind: .renderer,
                avTransportPath: "/upnp/control/rendertransport1",
                renderingControlPath: "/upnp/control/rendercontrol1",
                contentDirPath: nil)
            renderers = [fallback]
            selectedRendererID = fallback.id
            save()
        }
    }

    private func persistSelection() {
        d.set(selectedRendererID ?? "", forKey: "upnp.selRenderer")
        d.set(selectedServerID ?? "", forKey: "upnp.selServer")
        applyToAppConfig()
    }

    /// 选中设备 → 写回 AppConfig（全局生效）
    private func applyToAppConfig() {
        if let r = selectedRenderer {
            AppConfig.rendererHost = r.host
            AppConfig.rendererPort = r.port
        }
        if let s = selectedServer {
            AppConfig.mediaServerBase = "http://\(s.host):\(s.port)"
            AppConfig.contentDirControlPath = s.contentDirPath ?? "/upnp/control/ContentDirectory"
            AppConfig.serverKindRaw = s.serverKind?.rawValue ?? "dlna"
            AppConfig.serverUser = s.serverUser ?? ""
            AppConfig.serverPass = s.serverPass ?? ""
            Task { @MainActor in LibraryStore.shared.handleServerChanged() }
        }
    }

    // MARK: - 扫描

    func scan(timeoutMs: Int = 3000) async {
        scanning = true
        defer { scanning = false }
        // 先全部标记离线，扫描命中的再标记在线
        for i in renderers.indices { renderers[i].isOnline = false }
        for i in servers.indices { servers[i].isOnline = false }
        let hits = await SSDPScanner.scan(timeoutMs: timeoutMs)
        let before = renderers.count + servers.count
        ingest(hits: hits)
        let added = renderers.count + servers.count - before
        let onlineCount = renderers.filter(\.isOnline).count + servers.filter(\.isOnline).count
        lastScanSummary = hits.isEmpty
            ? "未发现设备。\(SSDPScanner.lastDiagnostics)。请确认 iPhone 与 NAS 同一路由器，且已允许 SoundWave 使用本地网络；也可手动添加（飞牛 NAS 通常填 IP:8200）。"
            : (added > 0 ? "发现 \(added) 台新设备（共 \(onlineCount) 台在线）" : "扫描完成，\(onlineCount) 台设备在线")
    }

    @discardableResult
    func ingest(hits: [SSDPScanner.DeviceHit]) {
        var changed = false
        for h in hits {
            if h.isRenderer {
                let dev = UPnPDevice(name: h.name, host: h.host, port: h.port, kind: .renderer,
                                     avTransportPath: h.avTransportPath ?? "/upnp/control/rendertransport1",
                                     renderingControlPath: h.renderingControlPath ?? "/upnp/control/rendercontrol1",
                                     contentDirPath: nil, isOnline: true)
                if let idx = renderers.firstIndex(where: { $0.id == dev.id }) {
                    renderers[idx].isOnline = true
                } else {
                    renderers.append(dev); changed = true
                }
            }
            if h.isServer {
                let dev = UPnPDevice(name: h.name, host: h.host, port: h.port, kind: .server,
                                     avTransportPath: nil, renderingControlPath: nil,
                                     contentDirPath: h.contentDirPath, isOnline: true)
                if let idx = servers.firstIndex(where: { $0.id == dev.id }) {
                    servers[idx].isOnline = true
                } else {
                    servers.append(dev); changed = true
                }
            }
        }
        if changed { save(); objectWillChange.send() }
    }

    // MARK: - 手动添加 / 删除

    /// 手动添加：尝试多个常见描述路径抓 description.xml；连不上返回 false（不再静默保存）
    /// 非 DLNA 服务器（Navidrome/Emby）跳过 UPnP 探测，直接按类型添加
    @discardableResult
    func addManual(kind: UPnPDevice.Kind, host: String, port: Int,
                   serverKind: ServerKind = .dlna,
                   serverUser: String = "", serverPass: String = "") async -> Bool {
        // DLNA 服务器：先尝试 UPnP 探测
        var hit: SSDPScanner.DeviceHit? = nil
        if serverKind == .dlna {
            for path in SSDPScanner.commonDescPaths {
                var req = URLRequest(url: URL(string: "http://\(host):\(port)\(path)")!)
                req.timeoutInterval = 4
                hit = await SSDPScanner.fetchDevice(request: req)
                if hit != nil { break }
            }
        }
        // DLNA 探测失败时：非 DLNA 类型直接构造 fallback，DLNA 返回 false
        var fallbackHit: SSDPScanner.DeviceHit?
        if serverKind != .dlna {
            fallbackHit = SSDPScanner.DeviceHit(name: host, host: host, port: port,
                                                isRenderer: false, isServer: true,
                                                avTransportPath: nil, renderingControlPath: nil,
                                                contentDirPath: nil)
        }
        guard var found = hit ?? fallbackHit else {
            return false
        }
        // 类型不符也接受（手动指定优先）：用户说它是服务器就按服务器
        if kind == .server {
            found = SSDPScanner.DeviceHit(name: found.name, host: found.host, port: found.port,
                                          isRenderer: false, isServer: true,
                                          avTransportPath: nil, renderingControlPath: nil,
                                          contentDirPath: found.contentDirPath)
        }
        // 构造设备：非 DLNA 服务器设置 serverKind 和凭据
        let dev = UPnPDevice(name: found.name, host: found.host, port: found.port,
                             kind: kind,
                             avTransportPath: kind == .renderer ? found.avTransportPath ?? "/upnp/control/rendertransport1" : nil,
                             renderingControlPath: kind == .renderer ? found.renderingControlPath ?? "/upnp/control/rendercontrol1" : nil,
                             contentDirPath: kind == .server ? found.contentDirPath : nil,
                             serverKind: kind == .server ? serverKind : nil,
                             serverUser: kind == .server && serverKind != .dlna ? serverUser : nil,
                             serverPass: kind == .server && serverKind != .dlna ? serverPass : nil)
        if kind == .server {
            if !servers.contains(where: { $0.id == dev.id }) { servers.append(dev) }
            selectedServerID = dev.id
        } else {
            if !renderers.contains(where: { $0.id == dev.id }) { renderers.append(dev) }
            selectedRendererID = dev.id
        }
        save()
        return true
    }

    func remove(_ device: UPnPDevice) {
        switch device.kind {
        case .renderer:
            renderers.removeAll { $0.id == device.id }
            if selectedRendererID == device.id { selectedRendererID = renderers.first?.id }
        case .server:
            servers.removeAll { $0.id == device.id }
            if selectedServerID == device.id { selectedServerID = servers.first?.id }
        }
        save()
    }
}
