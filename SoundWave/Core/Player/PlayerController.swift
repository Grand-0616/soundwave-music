import Foundation
import UIKit
import MediaPlayer

/// 播放编排：队列管理 + 推流到音箱/手机本机 + 锁屏集成
@MainActor
final class PlayerController: ObservableObject {
    static let shared = PlayerController()

    enum Output: String, CaseIterable {
        case speaker = "音箱 (DLNA)"
        case phone = "手机"
    }

    @Published var queue: [MediaItem] = []
    @Published var currentIndex: Int = 0
    @Published var currentArtwork: MPMediaItemArtwork?
    @Published var isPlaying: Bool = false
    @Published var currentTitle: String = ""
    @Published var currentArtist: String = ""
    @Published var currentAlbum: String = ""
    @Published var output: Output {
        didSet { AppConfig.outputRaw = output.rawValue }
    }
    /// 最近一次播放错误（播放页显示）
    @Published var lastPlayError: String?

    private let renderer = MediaRenderer.shared
    private let local = LocalPlayer.shared
    /// 播放代际令牌：切歌/切输出期间过期请求自动丢弃，防止并发 SetAVTransportURI 乱序
    private var playGeneration = 0

    /// 双模式聚合状态（UI 统一读取，不再直连 renderer/local）
    var effectiveIsPlaying: Bool {
        if output == .phone { return local.isPlaying }
        return renderer.transportState == "PLAYING"
    }
    var effectiveProgress: Double {
        let d = output == .phone ? local.durationSeconds : Double(renderer.durationSeconds)
        let p = output == .phone ? local.positionSeconds : Double(renderer.positionSeconds)
        guard d > 0 else { return 0 }
        return min(1, p / d)
    }

    private init() {
        output = Output(rawValue: AppConfig.outputRaw) ?? .speaker
        NowPlayingManager.shared.setupCommands()
        let np = NowPlayingManager.shared
        np.onPlay = { [weak self] in Task { await self?.resume() } }
        np.onPause = { [weak self] in Task { await self?.pause() } }
        np.onNext = { [weak self] in Task { await self?.next() } }
        np.onPrev = { [weak self] in Task { await self?.previous() } }
        np.onSeek = { [weak self] sec in Task { await self?.seek(toSeconds: sec) } }
        local.onEnded = { [weak self] in Task { await self?.next() } }
    }

    /// 播放一个曲目列表，从指定索引开始
    func play(_ items: [MediaItem], startIndex: Int = 0) async {
        guard !items.isEmpty, startIndex < items.count else { return }
        queue = items
        currentIndex = startIndex
        await playCurrent()
    }

    func playAlbum(_ album: MediaItem, tracks: [MediaItem]) async {
        await play(tracks, startIndex: 0)
    }

    /// 插入为下一首播放；队列为空则直接播放
    func insertNext(_ item: MediaItem) async {
        if queue.isEmpty {
            await play([item])
            return
        }
        let safeIdx = min(max(currentIndex, 0), queue.count - 1)
        var q = queue
        let insertAt = item.id == q[safeIdx].id ? safeIdx : safeIdx + 1
        q.insert(item, at: insertAt)
        queue = q
    }

    private func playCurrent() async {
        playGeneration += 1
        let gen = playGeneration
        guard queue.indices.contains(currentIndex) else { return }
        let item = queue[currentIndex]
        guard let url = item.resURL else { return }
        currentTitle = item.title
        currentArtist = item.artist ?? ""
        currentAlbum = item.album ?? ""
        isPlaying = true
        lastPlayError = nil
        loadArtwork(item)

        if output == .phone {
            local.play(url: url)
            updateLocalNowPlaying()
            return
        }
        // 音箱推流
        do {
            try await renderer.play(url: url)
        } catch {
            guard gen == playGeneration else { return }   // 期间用户已切歌/切输出，放弃本次降级
            logd("Play", "推流失败: \(error)")
            lastPlayError = "音箱推流失败：\(error.localizedDescription)"
            // 先停音箱再降级，防止 SetAVTransportURI 成功、Play 失败时音箱继续缓冲出声
            try? await renderer.stop()
            logd("Play", "自动切换到手机播放")
            output = .phone
            local.play(url: url)
            updateLocalNowPlaying()
        }
    }

    private func loadArtwork(_ item: MediaItem) {
        currentArtwork = nil
        guard let artURL = item.albumArtURI, let url = URL(string: artURL) else { return }
        let gen = playGeneration
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data),
               gen == self.playGeneration {
                self.currentArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
        }
    }

    func next() async {
        guard currentIndex + 1 < queue.count else {
            // 末曲播完：显式收尾，状态/锁屏/迷你条全部复位
            await stopAll()
            return
        }
        currentIndex += 1
        await playCurrent()
    }

    func previous() async {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        await playCurrent()
    }

    func togglePlayPause() async {
        if effectiveIsPlaying { await pause() } else { await resume() }
    }

    private func pause() async {
        isPlaying = false
        if output == .phone {
            local.pause()
        } else {
            try? await renderer.pause()
        }
    }

    private func resume() async {
        isPlaying = true
        if output == .phone {
            local.resume()
        } else {
            try? await renderer.resume()
        }
    }

    func seek(toSeconds: Double) async {
        if output == .phone {
            local.seek(toSeconds: toSeconds)
        } else {
            try? await renderer.seek(toSeconds: Int(toSeconds))
        }
    }

    func stopAll() async {
        playGeneration += 1                       // 使所有在途播放请求过期
        renderer.stopPolling()                    // 停轮询，防止覆盖手机锁屏卡片
        local.stop()
        try? await renderer.stop()
        isPlaying = false
        NowPlayingManager.shared.clear()
        cancelSleepTimer()
    }

    /// 切换输出（正在播放时无缝接管）
    func setOutput(_ o: Output) async {
        guard o != output else { return }
        let wasPlaying = isPlaying
        if output == .phone {
            local.stop()
        } else {
            renderer.stopPolling()                // 停轮询：不再用音箱状态覆盖手机锁屏
            try? await renderer.stop()
        }
        output = o
        if wasPlaying && queue.indices.contains(currentIndex) {
            await playCurrent()
        }
    }

    /// 手机模式刷新锁屏（每次曲目切换调；进度由系统根据 rate 自推）
    private func updateLocalNowPlaying() {
        NowPlayingManager.shared.updateFromLocal(
            title: currentTitle, artist: currentArtist, album: currentAlbum,
            position: local.positionSeconds, duration: local.durationSeconds,
            playing: local.isPlaying)
    }

    // MARK: - 睡眠定时

    @Published var sleepTimerEnd: Date?
    private var sleepTask: Task<Void, Never>?

    /// n 分钟后停止播放
    func scheduleStop(afterMinutes: Int) {
        guard afterMinutes > 0, afterMinutes < 100_000 else { return }
        cancelSleepTimer()
        sleepTimerEnd = Date().addingTimeInterval(TimeInterval(afterMinutes) * 60)
        logd("Sleep", "定时停止：\(afterMinutes) 分钟后")
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(afterMinutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.stopAll()
            self?.sleepTimerEnd = nil
        }
    }

    func cancelSleepTimer() {
        sleepTask?.cancel(); sleepTask = nil
        if sleepTimerEnd != nil { logd("Sleep", "定时停止已取消") }
        sleepTimerEnd = nil
    }
}
