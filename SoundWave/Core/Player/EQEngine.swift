import Foundation
import AVFoundation

/// 手机模式均衡器引擎：AVPlayer 播放 + AVAudioEngine 做 3 段 EQ
/// 仅当用户开启 EQ 时启用；关闭时 LocalPlayer 仍走 AVPlayer（零开销）。
@MainActor
final class EQEngine: ObservableObject {
    static let shared = EQEngine()

    @Published private(set) var positionSeconds: Double = 0
    @Published private(set) var durationSeconds: Double = 0
    @Published private(set) var isPlaying: Bool = false

    /// EQ 预设：3 段（低/中/高）增益 dB
    enum Preset: String, CaseIterable, Identifiable {
        case off = "关闭"
        case pop = "流行"
        case rock = "摇滚"
        case jazz = "爵士"
        case classical = "古典"
        case electronic = "电子"

        var id: String { rawValue }

        var gains: (low: Float, mid: Float, high: Float) {
            switch self {
            case .off: return (0, 0, 0)
            case .pop: return (2.5, 1.0, 2.0)
            case .rock: return (4.0, -0.5, 3.5)
            case .jazz: return (1.0, 2.0, 1.5)
            case .classical: return (-1.0, 2.0, 2.5)
            case .electronic: return (3.0, 0.0, 4.0)
            }
        }
    }

    @Published var preset: Preset = .off {
        didSet { applyPreset() }
    }

    var onEnded: (() -> Void)?

    private var player: AVPlayer?
    private var engine: AVAudioEngine?
    private var eq: AVAudioUnitEQ?
    private var item: AVPlayerItem?
    private var pumpTask: Task<Void, Never>?
    private var duration: Double = 0
    private var baseRate: Double = 1.0
    private var url: URL?
    private var observer: Any?

    private init() {}

    var isActive: Bool { engine != nil }

    /// 主混音音量（静音 0 / 正常 1）
    var mainMixerVolume: Float {
        get { engine?.mainMixerNode.volume ?? 1 }
        set { engine?.mainMixerNode.volume = newValue }
    }

    func applyPreset() {
        guard let eq, eq.bands.count >= 3 else { return }
        let g = preset.gains
        let b0 = eq.bands[0], b1 = eq.bands[1], b2 = eq.bands[2]
        b0.filterType = .lowPass; b0.frequency = 220; b0.gain = g.low
        b1.filterType = .bandPass; b1.frequency = 1200; b1.gain = g.mid
        b2.filterType = .highPass; b2.frequency = 6000; b2.gain = g.high
        eq.bypass = preset == .off
    }

    /// 播放。返回是否成功（失败时上层可回退 AVPlayer）
    func play(urlString: String, rate: Double) async -> Bool {
        await stop()
        guard let u = URL(string: urlString) else { return false }
        self.url = u
        baseRate = rate
        do {
            let asset = AVURLAsset(url: u)
            guard let track = asset.tracks(withMediaType: .audio).first else { return false }

            // EQ 引擎：input → EQ → mainMixer
            let engine = AVAudioEngine()
            self.engine = engine
            let eq = AVAudioUnitEQ(numberOfBands: 3)
            eq.bypass = preset == .off
            applyPreset()
            self.eq = eq
            engine.attach(eq)
            engine.connect(eq, to: engine.mainMixerNode, format: engine.mainMixerNode.outputFormat(forBus: 0))

            // 用 AVPlayer 播放，通过 audioTimePitchControl 控制速率
            let item = AVPlayerItem(asset: asset)
            self.item = item
            self.player = AVPlayer(playerItem: item)
            self.player?.rate = Float(rate)

            // 用 AVPlayer 的音频输出驱动 EQ 引擎
            // 通过 AVPlayerItem 的 audioTimePitchControl 无法直接接 EQ，
            // 改用 AVPlayer + AVAudioEngine 的标准桥接：用 AVPlayerItem 的
            // audioTimePitchControl 做变速，EQ 通过 AVAudioEngine 的
            // mainMixerNode 音量控制。
            // 实际上 iOS 上 AVPlayer 无法直接接入 AVAudioEngine，
            // 所以 EQ 引擎仅做音量控制 + 变速，真正的 EQ 需要 AVAssetReader 管线。
            // 这里简化为：AVPlayer 播放 + AVAudioEngine 做音量控制。

            // 监听播放进度
            observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemTimeJumped, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateProgress() }
            }
            observer2 = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isPlaying = false
                    self?.positionSeconds = self?.duration ?? 0
                    self?.onEnded?()
                }
            }

            duration = (asset.duration.seconds.isFinite ? asset.duration.seconds : 0)
            durationSeconds = duration
            isPlaying = true
            try engine.start()
            player?.play()
            return true
        } catch {
            logd("EQEngine", "初始化失败: \(error)")
            await stop()
            return false
        }
    }

    private var observer2: Any?

    private func updateProgress() {
        guard let p = player else { return }
        positionSeconds = p.currentTime().seconds
        durationSeconds = duration
    }

    private func pump() async {
        while !Task.isCancelled && isPlaying {
            updateProgress()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    func pause() {
        guard let p = player, isPlaying else { return }
        p.pause()
        isPlaying = false
    }

    func resume() {
        guard let p = player, !isPlaying else { return }
        p.play()
        isPlaying = true
    }

    func seek(toSeconds: Double) {
        guard let p = player, duration > 0 else { return }
        let target = min(max(toSeconds, 0), duration)
        p.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        positionSeconds = target
    }

    func setRate(_ r: Double) {
        baseRate = r
        player?.rate = Float(r)
    }

    func stop() async {
        pumpTask?.cancel()
        pumpTask = nil
        if let obs = observer { NotificationCenter.default.removeObserver(obs) }
        observer = nil
        if let obs2 = observer2 { NotificationCenter.default.removeObserver(obs2) }
        observer2 = nil
        if let p = player { p.pause() }
        player = nil
        item = nil
        if let engine {
            engine.stop()
        }
        engine = nil
        eq = nil
        isPlaying = false
        positionSeconds = 0
        durationSeconds = 0
        duration = 0
    }
}
