import Foundation

/// 媒体渲染器（华为 Sound 立体声组合）
/// AVTransport + RenderingControl。怪癖适配：不走 SSDP 组播发现，直接连配置的 IP/端口。
final class MediaRenderer: ObservableObject {
    static let shared = MediaRenderer()

    var host: String { AppConfig.rendererHost }
    var port: Int { AppConfig.rendererPort }
    private var soap: SoapClient { SoapClient(baseURL: URL(string: "http://\(AppConfig.rendererHost):\(AppConfig.rendererPort)")!) }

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

    private init() {}

    // MARK: - 播放控制

    /// 推一个 URL 到音箱并开始播放（SetAVTransportURI + Play）
    func play(url: String, metadata: String = "") async throws {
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
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Pause", args: [("InstanceID", "0")])
    }

    func stop() async throws {
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Stop", args: [("InstanceID", "0")])
    }

    func resume() async throws {
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Play", args: [("InstanceID", "0"), ("Speed", "1")])
    }

    func seek(toSeconds: Int) async throws {
        let h = toSeconds / 3600, m = (toSeconds % 3600) / 60, s = toSeconds % 60
        let target = String(format: "%02d:%02d:%02d", h, m, s)
        try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                            action: "Seek",
                            args: [("InstanceID", "0"), ("Unit", "REL_TIME"), ("Target", target)])
    }

    // MARK: - 音量

    func setVolume(_ v: Int) async throws {
        let clamped = max(0, min(100, v))
        try await soap.call(serviceType: Self.renderingControlType, controlPath: renderingControlPath,
                            action: "SetVolume",
                            args: [("InstanceID", "0"), ("Channel", "Master"), ("DesiredVolume", "\(clamped)")])
        await MainActor.run { self.volume = clamped }
    }

    func getVolume() async throws -> Int {
        let xml = try await soap.call(serviceType: Self.renderingControlType, controlPath: renderingControlPath,
                                      action: "GetVolume",
                                      args: [("InstanceID", "0"), ("Channel", "Master")])
        guard let v = XMLValue.first("CurrentVolume", in: xml), let n = Int(v) else { throw UPnPError.parseError }
        await MainActor.run { self.volume = n }
        return n
    }

    // MARK: - 状态轮询（替代 GENA：iOS 端起回调 HTTP 服务代价大，v1 用 1s 轮询，实测足够流畅）

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshOnce(silent: true)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func stopPolling() { pollTask?.cancel(); pollTask = nil }

    func refreshOnce(silent: Bool = false) async {
        do {
            let xml = try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                          action: "GetPositionInfo", args: [("InstanceID", "0")])
            let pos = XMLValue.first("RelTime", in: xml) ?? "0:00:00"
            let dur = XMLValue.first("TrackDuration", in: xml) ?? "0:00:00"
            let meta = XMLValue.first("TrackMetaData", in: xml) ?? ""
            let state = try await soap.call(serviceType: Self.avTransportType, controlPath: avTransportPath,
                                            action: "GetTransportInfo", args: [("InstanceID", "0")])
            let ts = XMLValue.first("CurrentTransportState", in: state) ?? "STOPPED"
            if let title = DIDLParser.title(fromMetaData: meta), !title.isEmpty {
                await MainActor.run { self.currentTrackTitle = title }
            }
            await MainActor.run {
                self.positionSeconds = Self.hmsToSeconds(pos)
                self.durationSeconds = Self.hmsToSeconds(dur)
                self.transportState = ts
            }
            _ = try? await getVolume()
            NowPlayingManager.shared.updateFromRenderer(self)
        } catch {
            if !silent { print("refresh error: \(error)") }
        }
    }

    static func hmsToSeconds(_ s: String) -> Int {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        return parts.count == 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2] : 0
    }
}
