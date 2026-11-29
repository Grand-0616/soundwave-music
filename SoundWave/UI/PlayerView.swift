import SwiftUI

/// 全屏播放页：封面模糊氛围背景 + 大封面 + 自定义进度条 + 循环/随机/速度/歌词（对标主流音乐 App）
struct PlayerView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @EnvironmentObject var theme: ThemeManager
    @EnvironmentObject var lyrics: LyricsStore
    @State private var art: UIImage?
    @State private var draggingProgress: Double?
    @State private var showLyrics = false
    @State private var showQueue = false
    @ObservedObject private var local = LocalPlayer.shared

    // 音量节流：拖动时 150ms 合并一次 SOAP
    @State private var pendingVolume: Int? = nil
    private func scheduleVolume(_ v: Int) { pendingVolume = v }

    // 统一进度源：手机模式取 LocalPlayer，音箱模式取 renderer
    private var posSec: Int { player.output == .phone ? Int(local.positionSeconds) : renderer.positionSeconds }
    private var durSec: Int { player.output == .phone ? Int(local.durationSeconds) : renderer.durationSeconds }
    private var isReallyPlaying: Bool { player.output == .phone ? local.isPlaying : renderer.transportState == "PLAYING" }
    private var posDouble: Double { player.output == .phone ? local.positionSeconds : Double(renderer.positionSeconds) }

    var body: some View {
        ZStack {
            // 氛围背景：封面放大模糊 + 深色压暗
            GeometryReader { geo in
                ZStack {
                    if let art {
                        Image(uiImage: art).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 60)
                            .scaleEffect(1.25)
                            .opacity(0.55)
                            .overlay(Color.black.opacity(0.45))
                            .ignoresSafeArea()
                    } else {
                        LinearGradient(colors: [Color(red: 0.18, green: 0.16, blue: 0.24), .black],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                    }
                }
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.6), value: player.currentTitle)

            VStack(spacing: 0) {
                // 顶部：下拉把手 + 输出切换
                HStack(spacing: 8) {
                    Spacer()
                    Menu {
                        ForEach(PlayerController.Output.allCases, id: \.self) { o in
                            Button {
                                Task { await player.setOutput(o) }
                            } label: {
                                Label(o.rawValue,
                                      systemImage: (player.output == o ? "checkmark" : (o == .phone ? "iphone" : "hifispeaker.2.fill")))
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: player.output == .phone ? "iphone" : "hifispeaker.2.fill")
                            Text(player.output == .phone ? "手机" : (DeviceStore.shared.selectedRenderer?.name ?? "立体声组合"))
                        }
                        .font(.caption2.weight(.semibold)).foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.14)))
                    }
                    Spacer()
                }
                .padding(.top, 14)

                if let err = player.lastPlayError {
                    Text(err)
                        .font(.caption2).foregroundColor(.orange)
                        .padding(.horizontal, 20).padding(.top, 8)
                        .lineLimit(2)
                }

                // 大封面
                ZStack {
                    if let art {
                        Image(uiImage: art).resizable().scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .shadow(color: .black.opacity(0.6), radius: 30, y: 14)
                    } else {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(LinearGradient(colors: [Color.indigo.opacity(0.6), Color.purple.opacity(0.35)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Image(systemName: "music.note").font(.system(size: 50)).foregroundColor(.white.opacity(0.8)))
                            .shadow(color: .black.opacity(0.6), radius: 30, y: 14)
                    }
                }
                .frame(width: UIScreen.main.bounds.width - 96,
                       height: UIScreen.main.bounds.width - 96)
                .padding(.top, 34)

                // 元信息
                VStack(spacing: 6) {
                    Text(player.currentTitle.isEmpty ? "未播放" : player.currentTitle)
                        .font(.title2.bold()).lineLimit(1)
                        .foregroundColor(.white)
                    Text([player.currentArtist, player.currentAlbum].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundColor(.white.opacity(0.62)).lineLimit(1)
                }
                .padding(.top, 30)

                // 自定义进度条
                VStack(spacing: 6) {
                    ModernProgress(
                        progress: progressValue,
                        onScrub: { v in draggingProgress = v },
                        onCommit: { v in
                            let target = v
                            Task {
                                await player.seek(toSeconds: target * Double(max(durSec, 1)))
                                draggingProgress = nil   // seek 完成后再释放，避免进度回跳
                            }
                        })
                    HStack {
                        Text(timeStr(posSec))
                        Spacer()
                        Text("-" + timeStr(max(durSec - posSec, 0)))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.55))
                }
                .padding(.horizontal, 30).padding(.top, 24)

                // 控制键
                HStack(spacing: 44) {
                    // 随机
                    Button { Task { player.toggleShuffle() } } label: {
                        Image(systemName: player.shuffleMode == .on ? "shuffle.circle.fill" : "shuffle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(player.shuffleMode == .on ? Color.accentColor : .white.opacity(0.85))
                    }
                    Button { Task { await player.previous() } } label: {
                        Image(systemName: "backward.end.fill").font(.system(size: 26, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    Button {
                        Task { await player.togglePlayPause() }
                    } label: {
                        ZStack {
                            Circle().fill(
                                LinearGradient(colors: [Color.accentColor.opacity(0.95), Color.accentColor.opacity(0.65)],
                                               startPoint: .top, endPoint: .bottom))
                            Image(systemName: isReallyPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundColor(.white)
                                .offset(x: isReallyPlaying ? 0 : 2)
                        }
                        .frame(width: 74, height: 74)
                        .shadow(color: Color.accentColor.opacity(0.45), radius: 18, y: 8)
                    }
                    Button { Task { await player.next() } } label: {
                        Image(systemName: "forward.end.fill").font(.system(size: 26, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                    }
                    // 循环
                    Button { Task { player.toggleRepeat() } } label: {
                        let m = player.repeatMode
                        Image(systemName: m == .one ? "repeat.1.circle.fill" : (m == .all ? "repeat.circle.fill" : "repeat"))
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(m != .off ? Color.accentColor : .white.opacity(0.85))
                    }
                }
                .padding(.top, 26)

                // 次级控制：速度 / 静音 / 音量 / 歌词 / 队列 / 定时
                HStack(spacing: 10) {
                    Menu {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { r in
                            Button("\(formatSpeed(r))x") { player.setSpeed(r) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "gauge").font(.system(size: 12))
                            Text(formatSpeed(player.playbackSpeed) + "x").font(.caption2.weight(.semibold))
                        }
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.12)))
                    }

                    Button { player.toggleMute() } label: {
                        Image(systemName: player.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 14))
                            .foregroundColor(player.muted ? Color.orange : .white.opacity(0.85))
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }

                    Button { showLyrics.toggle() } label: {
                        Image(systemName: "text.quote.opening").font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.85))
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    }

                    Button { showQueue.toggle() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "list.bullet").font(.system(size: 12))
                            Text("\(player.queue.count)").font(.caption2.weight(.semibold))
                        }
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.12)))
                    }

                    Menu {
                        ForEach([15, 30, 60], id: \.self) { m in
                            Button("\(m) 分钟后停止") { player.scheduleStop(afterMinutes: m) }
                        }
                        if player.sleepTimerEnd != nil {
                            Button(role: .destructive) { player.cancelSleepTimer() } label: { Label("取消定时", systemImage: "xmark") }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "timer").font(.system(size: 12))
                            Text(player.sleepTimerEnd.map { "剩余 \(Int($0.timeIntervalSinceNow / 60)) 分" } ?? "定时")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.white.opacity(0.12)))
                    }
                }
                .padding(.top, 18)

                // 音量（音箱模式调音箱；手机模式调本机）
                HStack(spacing: 12) {
                    Image(systemName: "speaker.fill").font(.system(size: 12)).foregroundColor(.white.opacity(0.5))
                    Slider(
                        value: Binding(
                            get: { Double(renderer.volume) },
                            set: { v in scheduleVolume(Int(v)) }
                        ), in: 0...100)
                        .tint(.white)
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 12)).foregroundColor(.white.opacity(0.5))
                }
                .padding(.horizontal, 34).padding(.top, 20)
                .opacity(player.output == .speaker ? 1 : 0)

                Spacer()
                Capsule().fill(Color.white.opacity(0.3)).frame(width: 38, height: 5).padding(.bottom, 10)
            }
            .foregroundStyle(.white)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLyrics) {
            LyricsView(player: player, local: local, renderer: renderer)
        }
        .sheet(isPresented: $showQueue) {
            QueueEditorView(player: player)
        }
        .task(id: player.currentArtwork) {
            if let img = player.currentArtwork?.image(at: CGSize(width: 600, height: 600)) { art = img }
        }
        .task(id: player.currentItem?.id) {
            await lyrics.load(for: player.currentItem ?? MediaItem(id: "", title: "", isContainer: false, resURL: nil, albumArtURI: nil, artist: nil, album: nil, duration: nil))
        }
        .task {
            await renderer.refreshOnce()
        }
        .onChange(of: pendingVolume) { _, v in
            guard let v else { return }
            Task {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard pendingVolume == v else { return }
                pendingVolume = nil
                try? await renderer.setVolume(v)
            }
        }
    }

    private var progressValue: Double {
        if let d = draggingProgress { return d }
        guard durSec > 0 else { return 0 }
        return min(1, Double(posSec) / Double(durSec))
    }

    private func formatSpeed(_ r: Double) -> String {
        String(format: "%.2f", r)
    }

    private func controlPillLabel(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 13))
            Text(text).font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(.white.opacity(0.1)))
    }

    private func timeStr(_ s: Int) -> String {
        String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 歌词全屏页：当前行高亮放大，自动滚动
struct LyricsView: View {
    @ObservedObject var player: PlayerController
    @ObservedObject var local: LocalPlayer
    @ObservedObject var renderer: MediaRenderer
    @EnvironmentObject var lyrics: LyricsStore
    @State private var scrollProxy: ScrollViewProxy?

    private var posDouble: Double { player.output == .phone ? local.positionSeconds : Double(renderer.positionSeconds) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    if lyrics.lines.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "text.quote.opening").font(.system(size: 40)).foregroundColor(.white.opacity(0.4))
                            Text("暂无歌词").font(.subheadline).foregroundColor(.white.opacity(0.5))
                        }
                        .frame(maxWidth: .infinity).padding(.top, 120)
                    } else {
                        VStack(spacing: 16) {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.0) { idx, line in
                                Text(line.text.isEmpty ? "♪" : line.text)
                                    .id(idx)
                                    .font(LyricsStore.currentLineIndex(lines: lyrics.lines, at: posDouble) == idx ? .title3.bold() : .body)
                                    .foregroundColor(LyricsStore.currentLineIndex(lines: lyrics.lines, at: posDouble) == idx ? .white : .white.opacity(0.35))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                        }
                        .padding(.top, 120).padding(.bottom, 200)
                    }
                }
                .onChange(of: posDouble) { _ in
                    scrollProxy = proxy
                    let idx = LyricsStore.currentLineIndex(lines: lyrics.lines, at: posDouble)
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(idx, anchor: .center) }
                }
                .onAppear { scrollProxy = proxy }
            }
            VStack {
                HStack {
                    Button { } label: { Image(systemName: "xmark").font(.system(size: 18)).foregroundColor(.white) }
                    Spacer()
                }
                .padding()
                Spacer()
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// 队列编辑器：查看/删除/清空
struct QueueEditorView: View {
    @ObservedObject var player: PlayerController

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.0) { idx, item in
                    HStack(spacing: 10) {
                        if idx == player.currentIndex {
                            Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                        }
                        Text(item.title)
                            .font(.body.weight(idx == player.currentIndex ? .semibold : .regular))
                        Spacer()
                        Text(item.artist ?? "").font(.caption).foregroundColor(.secondary)
                        Button {
                            Task { await player.removeFromQueue(at: idx) }
                        } label: {
                            Image(systemName: "trash").foregroundColor(.red.opacity(0.7))
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { Task { await player.removeFromQueue(at: idx) } } label: { Label("删除", systemImage: "trash") }
                    }
                }
                if player.queue.isEmpty {
                    Text("队列为空").foregroundColor(.secondary)
                }
            }
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { Task { await player.clearQueue() } } label: { Label("清空", systemImage: "trash") }
                }
            }
        }
    }
}

/// 现代细进度条：拖动时圆点放大
struct ModernProgress: View {
    let progress: Double
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var isDragging = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22)).frame(height: 5)
                Capsule().fill(Color.white)
                    .frame(width: max(6, w * progress), height: 5)
                Circle()
                    .fill(Color.white)
                    .frame(width: isDragging ? 16 : 11, height: isDragging ? 16 : 11)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    .offset(x: max(0, min(w * progress - (isDragging ? 8 : 5.5), w - (isDragging ? 16 : 11))))
                    .animation(.spring(duration: 0.2), value: isDragging)
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        isDragging = true
                        onScrub(min(1, max(0, g.location.x / max(w, 1))))
                    }
                    .onEnded { g in
                        isDragging = false
                        onCommit(min(1, max(0, g.location.x / max(w, 1))))
                    }
            )
        }
        .frame(height: 18)
    }
}
