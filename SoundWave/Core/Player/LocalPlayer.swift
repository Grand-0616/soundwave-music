import Foundation
import AVFoundation

/// 手机本机播放兜底：AVPlayer 直接拉 NAS HTTP 直链
@MainActor
final class LocalPlayer: ObservableObject {
    static let shared = LocalPlayer()

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    @Published var positionSeconds: Double = 0
    @Published var durationSeconds: Double = 0
    @Published var isPlaying: Bool = false

    var onEnded: (() -> Void)?

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func play(url: String) {
        stop()
        guard let u = URL(string: url) else { return }
        logd("LocalPlay", "本机播放 \(url)")
        let p = AVPlayer(url: u)
        player = p
        isPlaying = true

        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            // 主队列回调不等于 MainActor，显式跳回主 actor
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

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func resume() {
        guard let p = player else { return }
        // 已播完的 item 再 play() 无效，回到开头
        if let item = p.currentItem, CMTIME_IS_NUMERIC(item.duration) && item.duration.value > 0,
           item.currentTime() >= item.duration {
            p.seek(to: .zero)
        }
        p.play()
        isPlaying = true
    }

    func seek(toSeconds: Double) {
        player?.seek(to: CMTime(seconds: toSeconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        if let o = timeObserver { player?.removeTimeObserver(o); timeObserver = nil }
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        player = nil
        positionSeconds = 0
        durationSeconds = 0
        isPlaying = false
    }
}
