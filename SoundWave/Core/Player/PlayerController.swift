import Foundation
import UIKit
import MediaPlayer

/// 播放编排：队列管理 + 循环/随机 + 推流到音箱/手机本机 + 锁屏集成 + 历史
@MainActor
final class PlayerController: ObservableObject {
    static let shared = PlayerController()

    enum Output: String, CaseIterable {
        case speaker = "音箱 (DLNA)"
        case phone = "手机"
    }

    enum RepeatMode: String, CaseIterable {
        case off = "不循环"
        case all = "列表循环"
        case one = "单曲循环"
    }

    enum ShuffleMode: String, CaseIterable {
        case off = "顺序播放"
        case on = "随机播放"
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
    @Published var repeatMode: RepeatMode {
        didSet { AppConfig.repeatRaw = repeatMode.rawValue }
    }
    @Published var shuffleMode: ShuffleMode {
        didSet { AppConfig.shuffleRaw = shuffleMode.rawValue }
    }
    @Published var playbackSpeed: Double {
        didSet { AppConfig.speedRaw = String(playbackSpeed) }
    }
    @Published var muted: Bool {
        didSet { AppConfig.mutedRaw = muted ? "1" : "0" }
    }
    /// 最近一次播放错误（播放页显示）
    @Published var lastPlayError: String?
    /// 队列是否为随机排列（供 UI 显示随机标记）
    @Published var queueIsShuffled: Bool = false

    private let renderer = MediaRenderer.shared
    private let local = LocalPlayer.shared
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
    var currentItem: MediaItem? { queue.indices.contains(currentIndex) ? queue[currentIndex] : nil }

    private init() {
        output = Output(rawValue: AppConfig.outputRaw) ?? .speaker
        repeatMode = RepeatMode(rawValue: AppConfig.repeatRaw) ?? .off
        shuffleMode = ShuffleMode(rawValue: AppConfig.shuffleRaw) ?? .off
        playbackSpeed = Double(AppConfig.speedRaw) ?? 1.0
        muted = AppConfig.mutedRaw == "1"
        NowPlayingManager.shared.setupCommands()
        let np = NowPlayingManager.shared
        np.onPlay = { [weak self] in Task { await self?.resume() } }
        np.onPause = { [weak self] in Task { await self?.pause() } }
        np.onNext = { [weak self] in Task { await self?.next() } }
        np.onPrev = { [weak self] in Task { await self?.previous() } }
        np.onSeek = { [weak self] sec in Task { await self?.seek(toSeconds: sec) } }
        local.onEnded = { [weak self] in Task { await self?.next() } }
    }

    // MARK: - 播放控制

    /// 播放一个曲目列表，从指定索引开始
    func play(_ items: [MediaItem], startIndex: Int = 0) async {
        guard !items.isEmpty, startIndex < items.count else { return }
        queue = buildOrder(items)
        queueIsShuffled = shuffleMode == .on
        currentIndex = startIndex
        await playCurrent()
    }

    func playAlbum(_ album: MediaItem, tracks: [MediaItem]) async {
        await play(tracks, startIndex: 0)
    }

    private func buildOrder(_ items: [MediaItem]) -> [MediaItem] {
        if shuffleMode == .on {
            return items.shuffled()
        }
        return items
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

    // 队列操作
    func removeFromQueue(at index: Int) async {
        guard queue.indices.contains(index) else { return }
        if index == currentIndex {
            queue.remove(at: index)
            if queue.isEmpty { await stopAll(); return }
            currentIndex = min(currentIndex, queue.count - 1)
            await playCurrent()
        } else {
            queue.remove(at: index)
            if index < currentIndex { currentIndex -= 1 }
        }
    }

    func moveInQueue(from: Int, to: Int) async {
        guard queue.indices.contains(from), queue.indices.contains(to), from != to else { return }
        let item = queue.remove(at: from)
        queue.insert(item, at: to)
        if from == currentIndex { currentIndex = to }
        else if from < currentIndex && to >= currentIndex { currentIndex -= 1 }
        else if from > currentIndex && to <= currentIndex { currentIndex += 1 }
    }

    func clearQueue() async {
        await stopAll()
        queue = []
        currentIndex = 0
        queueIsShuffled = false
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
        FavoritesStore.shared.recordHistory(item)

        if output == .phone {
            await local.play(url: url, rate: playbackSpeed)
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
            try? await renderer.stop()
            logd("Play", "自动切换到手机播放")
            output = .phone
            await local.play(url: url, rate: playbackSpeed)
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
        if repeatMode == .one {
            await playCurrent()
            return
        }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            await playCurrent()
        } else {
            await wrapOrStop()
        }
    }

    func previous() async {
        if currentIndex > 0 {
            currentIndex -= 1
            await playCurrent()
        } else {
            await playCurrent()   // 第一首，重播
        }
    }

    private func wrapOrStop() async {
        if repeatMode == .all, !queue.isEmpty {
            currentIndex = 0
            await playCurrent()
        } else {
            await stopAll()
        }
    }

    func toggleRepeat() {
        repeatMode = ([\.off, .all, .one] as [RepeatMode])[([\.off, .all, .one] as [RepeatMode]).firstIndex(of: repeatMode)! + 1 % 3]
    }

    func toggleShuffle() {
        shuffleMode = shuffleMode == .off ? .on : .off
        if shuffleMode == .on, !queue.isEmpty, currentIndex > 0 {
            // 保持当前曲目在最前，其余打乱
            let current = queue[currentIndex]
            let rest = queue.indices.filter { $0 != currentIndex }.map { queue[$0] }
            queue = [current] + rest.shuffled()
            currentIndex = 0
        }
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

    func setSpeed(_ r: Double) {
        playbackSpeed = r
        local.setRate(r)
    }

    func toggleMute() {
        muted.toggle()
        local.toggleMute()
    }

    func stopAll() async {
        playGeneration += 1                       // 使所有在途播放请求过期
        renderer.stopPolling()                    // 停轮询，防止覆盖手机锁屏卡片
        await local.stop()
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
            await local.stop()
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
