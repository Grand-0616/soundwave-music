import Foundation

/// 媒体渲染器（华为 Sound 立体声组合）
/// AVTransport + RenderingControl。怪癖适配：不走 SSDP 组播发现，直接连配置的 IP/端口。
/// @MainActor：所有 @Published 写入天然在主线程，消除轮询/外部调用并发覆盖。
@MainActor
final class MediaRenderer: ObservableObject {
    static let shared = MediaRenderer()

    var host: String { AppConfig.rendererHost }
    var port: Int { AppConfig.rendererPort }

    private var soap: SoapClient? {
        guard !AppConfig.rendererHost.isEmpty else { return nil }
        var c = URLComponents()
        c.scheme = "http"
        c.host = AppConfig.rendererHost
        c.port = AppConfig.rendererPort
        guard let u = c.url else { return nil }
        return SoapClient(baseURL: u)
    }

    // 华为 Sound 实测 controlURL（description.xml 已验证）；换设备时从 DeviceStore 取
    static let avTransportType = "urn:schemas-upnp-org:service:AVTransport:1"
    static let renderingControlType = "urn:schemas-upnp-org:service:RenderingControl:1"
    var avTransportPath: String { DeviceStore.shared.selectedRenderer?.avTransportPath ?? "/upnp/control/rendertransport1" }
    var renderingControlPath: String { DeviceStore.shared.selectedRenderer?.renderingControlPath ?? "/upnp/control/rendercontrol1" }

    @Published var volume: Int = 0
    @Published var transportState: String = "STOPPED"   // PLAYING / PAUSED_PLAYBACK / STOPPED
    @Published var currentTrackTitle: String = ""
    @Published var positionSeconds: Int = 0
    @Published var durationSeconds: Int = 0
    @Published var muted: Bool = false

    private var pollTask: Task<Void, Never>?
    private var refreshing = false
    private var consecutiveFailures = 0

    private init() {}

    // MARK: - 播放控制

    /// 推一个 URL 到音箱并开始播放（SetAVTransportURI + Play）
    func play(url: String, metadata: String = "") async throws {
        guard let soap else { throw UPnPError.notFound }
        logd("Render", "SetAVTransportURI → http://\(host):\(port)\(avTransportPath) url=\(url.prefix(100))")
        do {
            let r1 = try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                action: "SetAVTransportURI",
                                args: [("InstanceID", "0"), ("CurrentURI", url), ("CurrentURIMetaData", metadata)])
            logd("Render", "SetAVTransportURI OK: \(String(r1.prefix(200)).replacingOccurrences(of: "\n", with: " "))")
        } catch {
            logd("Render", "SetAVTransportURI ❌ \(error)")
            throw error
        }
        do {
            let r2 = try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                action: "Play",
                                args: [("InstanceID", "0"), ("Speed", "1")])
            logd("Render", "Play OK: \(String(r2.prefix(200)).replacingOccurrences(of: "\n", with: " "))")
        } catch {
            logd("Render", "Play ❌ \(error)")
            throw error
        }
        startPolling()
    }

    func pause() async throws {
        guard let soap else { throw UPnPError.notFound }
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Pause", args: [("InstanceID", "0")])
    }

    func stop() async throws {
        guard let soap else { throw UPnPError.notFound }
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Stop", args: [("InstanceID", "0")])
    }

    func resume() async throws {
        guard let soap else { throw UPnPError.notFound }
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Play", args: [("InstanceID", "0"), ("Speed", "1")])
    }

    func seek(toSeconds: Int) async throws {
        guard let soap else { throw UPnPError.notFound }
        let h = toSeconds / 3600, m = (toSeconds % 3600) / 60, s = toSeconds % 60
        let target = String(format: "%02d:%02d:%02d", h, m, s)
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Seek",
                            args: [("InstanceID", "0"), ("Unit", "REL_TIME"), ("Target", target)])
    }

    // MARK: - 音量

    func setVolume(_ v: Int) async throws {
        guard let soap else { throw UPnPError.notFound }
        let clamped = max(0, min(100, v))
        try await soap.call(serviceType: Self.renderingControlType, controlPath: renderingControlPath,
                            action: "SetVolume",
                            args: [("InstanceID", "0"), ("Channel", "Master"), ("DesiredVolume", "\(clamped)")])
        volume = clamped
    }

    func getVolume() async throws -> Int {
        guard let soap else { throw UPnPError.notFound }
        let xml = try await soap.call(serviceType: Self.renderingControlType, controlPath: renderingControlPath,
                                      action: "GetVolume",
                                      args: [("InstanceID", "0"), ("Channel", "Master")])
        guard let v = XMLValue.first("CurrentVolume", in: xml), let n = Int(v) else { throw UPnPError.parseError }
        volume = n
        return n
    }

    // MARK: - 状态轮询（替代 GENA：iOS 端起回调 HTTP 服务代价大，v1 用轮询）
    // 失败退避：连续失败越多间隔越长（1s→2s→4s…最多 30s），恢复成功立刻回到 1s。

    func startPolling() {
        pollTask?.cancel()
        consecutiveFailures = 0
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshOnce(silent: true)
                let delay: UInt64 = self.consecutiveFailures == 0
                    ? 1_000_000_000
                    : UInt64(min(30, 1 << min(self.consecutiveFailures, 5))) * 1_000_000_000
                try? await Task.sleep(nanoseconds: delay)
            }
        }
    }

    func stopPolling() { pollTask?.cancel(); pollTask = nil }

    /// 重入保护：轮询与外部调用（启动预热/播放页 task）并发时只跑一份，避免旧响应覆盖新值
    func refreshOnce(silent: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        guard let soap else {
            if !silent { logd("Render", "refreshOnce 跳过：渲染器地址未配置") }
            return
        }
        do {
            // 两个查询相互独立，并行发出，轮询延迟减半
            async let posXML = soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                         action: "GetPositionInfo", args: [("InstanceID", "0")])
            async let stateXML = soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                           action: "GetTransportInfo", args: [("InstanceID", "0")])
            let (xml, state) = try await (posXML, stateXML)
            let pos = XMLValue.first("RelTime", in: xml) ?? "0:00:00"
            let dur = XMLValue.first("TrackDuration", in: xml) ?? "0:00:00"
            let meta = XMLValue.first("TrackMetaData", in: xml) ?? ""
            let ts = XMLValue.first("CurrentTransportState", in: state) ?? "STOPPED"
            currentTrackTitle = DIDLParser.title(fromMetaData: meta) ?? ""
            // 解析失败保留旧值，避免进度闪回起点
            if let p = Self.hmsToSeconds(pos) { positionSeconds = p }
            if let d = Self.hmsToSeconds(dur) { durationSeconds = d }
            transportState = ts
            _ = try? await getVolume()
            consecutiveFailures = 0
            NowPlayingManager.shared.updateFromRenderer(self)
        } catch {
            consecutiveFailures += 1
            if !silent { logd("Render", "refresh ❌ (\(consecutiveFailures)): \(error)") }
        }
    }

    /// "H:MM:SS" → 秒；格式不符返回 nil（调用方保留旧值）
    static func hmsToSeconds(_ s: String) -> Int? {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }
}
