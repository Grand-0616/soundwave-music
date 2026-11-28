import Foundation
import MediaPlayer

/// 锁屏 / 控制中心 Now Playing 集成（系统标准卡片，无 Live Activity）
final class NowPlayingManager {
    static let shared = NowPlayingManager()

    private var commandCenter: MPRemoteCommandCenter { MPRemoteCommandCenter.shared() }
    private var configured = false

    /// 由 PlayerController 提供回调
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrev: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onVolume: ((Float) -> Void)? // 系统音量键 → 音箱音量（可选映射）

    private init() {}

    func setupCommands() {
        guard !configured else { return }
        configured = true
        commandCenter.playCommand.addTarget { [weak self] _ in self?.onPlay?(); return .success }
        commandCenter.pauseCommand.addTarget { [weak self] _ in self?.onPause?(); return .success }
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if self.isPlaying { self.onPause?() } else { self.onPlay?() }
            return .success
        }
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in self?.onNext?(); return .success }
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in self?.onPrev?(); return .success }
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] ev in
            guard let ev = ev as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.onSeek?(ev.positionTime)
            return .success
        }
    }

    private var isPlaying: Bool {
        (MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? 0) > 0
    }

    /// 用渲染器状态刷新锁屏卡片
    func updateFromRenderer(_ r: MediaRenderer) {
        Task { @MainActor in
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: r.currentTrackTitle.isEmpty ? "未知曲目" : r.currentTrackTitle,
                MPMediaItemPropertyArtist: "",
                MPMediaItemPropertyAlbumTitle: "",
                MPMediaItemPropertyPlaybackDuration: max(Double(r.durationSeconds), 0.1),
                MPNowPlayingInfoPropertyElapsedPlaybackTime: r.positionSeconds,
                MPNowPlayingInfoPropertyPlaybackRate: r.transportState == "PLAYING" ? 1.0 : 0.0,
                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
            ]
            if let art = PlayerController.shared.currentArtwork {
                info[MPMediaItemPropertyArtwork] = art
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    /// 手机本机播放模式刷新锁屏卡片
    @MainActor
    func updateFromLocal(title: String, artist: String, album: String, position: Double, duration: Double, playing: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "未知曲目" : title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPMediaItemPropertyPlaybackDuration: max(duration, 0.1),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let art = PlayerController.shared.currentArtwork {
            info[MPMediaItemPropertyArtwork] = art
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        Task { @MainActor in
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        }
    }
}
