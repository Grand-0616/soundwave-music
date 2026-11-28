import Foundation
import UIKit
import MediaPlayer

/// 播放编排：队列管理 + 推流到音箱 + 锁屏集成
@MainActor
final class PlayerController: ObservableObject {
    static let shared = PlayerController()

    @Published var queue: [MediaItem] = []
    @Published var currentIndex: Int = 0
    @Published var currentArtwork: MPMediaItemArtwork?
    @Published var isPlaying: Bool = false
    @Published var currentTitle: String = ""
    @Published var currentArtist: String = ""
    @Published var currentAlbum: String = ""

    private let renderer = MediaRenderer.shared

    private init() {
        NowPlayingManager.shared.setupCommands()
        let np = NowPlayingManager.shared
        np.onPlay = { [weak self] in Task { try? await self?.renderer.resume() } }
        np.onPause = { [weak self] in Task { try? await self?.renderer.pause() } }
        np.onNext = { [weak self] in Task { await self?.next() } }
        np.onPrev = { [weak self] in Task { await self?.previous() } }
        np.onSeek = { [weak self] sec in Task { try? await self?.renderer.seek(toSeconds: Int(sec)) } }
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

    private func playCurrent() async {
        guard queue.indices.contains(currentIndex) else { return }
        let item = queue[currentIndex]
        guard let url = item.resURL else { return }
        currentTitle = item.title
        currentArtist = item.artist ?? ""
        currentAlbum = item.album ?? ""
        isPlaying = true
        loadArtwork(item)
        do {
            try await renderer.play(url: url)
        } catch {
            print("play error: \(error)")
        }
    }

    private func loadArtwork(_ item: MediaItem) {
        currentArtwork = nil
        guard let artURL = item.albumArtURI, let url = URL(string: artURL) else { return }
        Task {
            if let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) {
                currentArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            }
        }
    }

    func next() async {
        guard currentIndex + 1 < queue.count else { return }
        currentIndex += 1
        await playCurrent()
    }

    func previous() async {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
        await playCurrent()
    }

    func togglePlayPause() async {
        if isPlaying {
            try? await renderer.pause()
            isPlaying = false
        } else {
            try? await renderer.resume()
            isPlaying = true
        }
    }

    /// 定时停止（分钟）
    func scheduleStop(afterMinutes: Int) {
        Task {
            try? await Task.sleep(nanoseconds: UInt64(afterMinutes) * 60_000_000_000)
            try? await renderer.stop()
        }
    }
}
