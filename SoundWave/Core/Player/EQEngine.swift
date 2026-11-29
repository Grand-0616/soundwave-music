import Foundation
import AVFoundation

/// 手机模式均衡器引擎：AVAssetReader 解码 → AVAudioEngine → AVAudioUnitEQ → 输出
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

    private var engine: AVAudioEngine?
    private var reader: AVAssetReader?
    private var converter: AVAudioConverter?
    private var eq: AVAudioUnitEQ?
    private var pitch: AVAudioUnitTimePitch?
    private var pumpTask: Task<Void, Never>?
    private var duration: Double = 0
    private var baseRate: Double = 1.0
    private var url: URL?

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
        b0.filterType = .lowPass; b0.frequency = 220; b0.Q = 0.9; b0.gain = g.low
        b1.filterType = .bandPass; b1.frequency = 1200; b1.Q = 0.9; b1.gain = g.mid
        b2.filterType = .highPass; b2.frequency = 6000; b2.Q = 0.9; b2.gain = g.high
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
            guard let track = asset.tracks(for: .audio).first else { return false }
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputFormat: nil)
            reader.add(output)
            if !reader.startReading() { return false }

            let engine = AVAudioEngine()
            self.engine = engine
            let eq = AVAudioUnitEQ(numberOfBands: 3)
            eq.bypass = preset == .off
            self.eq = eq
            let pitch = AVAudioUnitTimePitch()
            pitch.playbackRate = Float(rate)
            self.pitch = pitch

            engine.attach(eq)
            engine.attach(pitch)
            engine.connect(eq, to: pitch)
            engine.connect(pitch, to: engine.mainMixerNode)

            let target = engine.inputNode.outputFormat(forBus: 0)
            guard target.sampleRate > 0 else { return false }
            let converter = AVAudioConverter(from: output.audioTrackFormat ?? target, to: target)
            self.converter = converter

            engine.inputNode.installTap(onBus: 0, bufferSize: 8192, format: target) { [weak self] buf, _ in
                guard let self, let conv = self.converter else { return }
                var cb = buf
                var err: NSError?
                while let out = try? conv.convert(from: cb, error: &err) {
                    if let out { self.engine?.render(out) }
                    if out == nil { break }
                }
            }
            try engine.start()

            // 时长 & 抽水循环
            duration = (asset.duration.seconds.isFinite ? asset.duration.seconds : 0)
            durationSeconds = duration
            isPlaying = true
            pumpTask = Task { [weak self] in await self?.pump() }
            return true
        } catch {
            logd("EQEngine", "初始化失败: \(error)")
            await stop()
            return false
        }
    }

    private func pump() async {
        guard let reader, let url else { return }
        // 用 reader 进度驱动位置（不依赖系统时钟，暂停恢复都准）
        while !Task.isCancelled && isPlaying {
            let t = reader.currentTime
            positionSeconds = t * baseRate
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        if reader.status == .readingCompleted || reader.status == .failed {
            isPlaying = false
            positionSeconds = duration
            onEnded?()
        }
    }

    func pause() {
        guard let engine, isPlaying else { return }
        engine.pause()
        isPlaying = false
    }

    func resume() {
        guard let engine, !isPlaying else { return }
        engine.resume()
        isPlaying = true
    }

    func seek(toSeconds: Double) {
        guard let reader, duration > 0 else { return }
        let target = min(max(toSeconds, 0), duration)
        let t = CMTime(seconds: target / baseRate, preferredTimescale: 600)
        reader.seek(to: t)
        positionSeconds = target
    }

    func setRate(_ r: Double) {
        baseRate = r
        pitch?.playbackRate = Float(r)
    }

    func stop() async {
        pumpTask?.cancel()
        pumpTask = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        if let reader { reader.cancel() }
        engine = nil
        reader = nil
        converter = nil
        eq = nil
        pitch = nil
        isPlaying = false
        positionSeconds = 0
        durationSeconds = 0
    }
}
