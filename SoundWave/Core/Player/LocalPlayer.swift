import Foundation
import AVFoundation
import Combine

/// 手机本机播放兜底：AVPlayer 直接拉 NAS HTTP 直链。
/// 可选接入 EQEngine（开启均衡器时），对外接口不变。
@MainActor
final class LocalPlayer: ObservableObject {
    static let shared = LocalPlayer()

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    @Published var positionSeconds: Double = 0
    @Published var durationSeconds: Double = 0
    @Published var isPlaying: Bool = false
    @Published private(set) var muted: Bool = false

    var onEnded: (() -> Void)?

    /// 是否走 EQ 引擎（均衡器开启时）
    var eqEnabled: Bool = false

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func play(url: String, rate: Double = 1.0) async {
        await stop()
        if eqEnabled {
            await EQEngine.shared.play(urlString: url, rate: rate)
            bridgeEQ()
            if EQEngine.shared.isPlaying { return }
            // EQ 失败回退 AVPlayer
        }
        guard let u = URL(string: url) else { return }
        logd("LocalPlay", "本机播放 \(url)")
        let p = AVPlayer(url: u)
        player = p
        p.volume = muted ? 0 : 1
        if let item = p.currentItem {
            item.audioTimePitchControl?.rate = Float(rate)
        }
        isPlaying = true

        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.positionSeconds = t.seconds
                if let d = p.currentItem?.duration.seconds, d.isFinite {
                    self.durationSeconds = d
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onEnded?() }
        }
        p.play()
    }

    private func bridgeEQ() {
        cancellables.removeAll()
        EQEngine.shared.$positionSeconds.sink { [weak self] v in self?.positionSeconds = v }
            .store(in: &cancellables)
        EQEngine.shared.$durationSeconds.sink { [weak self] v in self?.durationSeconds = v }
            .store(in: &cancellables)
        EQEngine.shared.$isPlaying.sink { [weak self] v in self?.isPlaying = v }
            .store(in: &cancellables)
        EQEngine.shared.onEnded = { [weak self] in self?.onEnded?() }
    }

    func pause() {
        if EQEngine.shared.isActive { EQEngine.shared.pause(); return }
        player?.pause()
        isPlaying = false
    }

    func resume() {
        if EQEngine.shared.isActive { EQEngine.shared.resume(); return }
        guard let p = player else { return }
        if let item = p.currentItem, CMTIME_IS_NUMERIC(item.duration) && item.duration.value > 0,
           item.currentTime() >= item.duration {
            p.seek(to: .zero)
        }
        p.play()
        isPlaying = true
    }

    func seek(toSeconds: Double) {
        if EQEngine.shared.isActive { EQEngine.shared.seek(toSeconds: toSeconds); return }
        player?.seek(to: CMTime(seconds: toSeconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ r: Double) {
        if EQEngine.shared.isActive { EQEngine.shared.setRate(r); return }
        player?.currentItem?.audioTimePitchControl?.rate = Float(r)
    }

    func toggleMute() {
        muted.toggle()
        if EQEngine.shared.isActive {
            EQEngine.shared.mainMixerVolume = muted ? 0 : 1
        } else if let p = player {
            p.volume = muted ? 0 : 1
        }
    }

    func stop() async {
        cancellables.removeAll()
        if EQEngine.shared.isActive { await EQEngine.shared.stop() }
        if let o = timeObserver { player?.removeTimeObserver(o); timeObserver = nil }
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        player = nil
        positionSeconds = 0
        durationSeconds = 0
        isPlaying = false
    }
}
