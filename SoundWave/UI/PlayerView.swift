import SwiftUI

/// 全屏播放页：封面 + 唱片 + 封面色氛围背景 + 毛玻璃控制层
struct PlayerView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @EnvironmentObject var theme: ThemeManager
    @State private var art: UIImage?
    @State private var volumeSlider: Double = 0

    var body: some View {
        ZStack {
            // 氛围背景：中性深底 + 封面主色微染
            theme.ambientColor
                .opacity(theme.tintLevel.opacity)
                .ignoresSafeArea()
                .background(
                    LinearGradient(colors: [
                        Color(.systemGray6).opacity(0.9),
                        Color(.systemBackground)
                    ], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                )

            VStack(spacing: 0) {
                Capsule().fill(Color(.systemFill)).frame(width: 38, height: 5).padding(.top, 9)
                HStack {
                    Spacer()
                    Text("立体声组合 · \(renderer.transportState == "PLAYING" ? "拉流中" : "已暂停")")
                        .font(.caption).foregroundColor(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(.ultraThinMaterial))
                    Spacer()
                }
                .padding(.top, 12)

                // 封面 + 唱片
                ZStack(alignment: .trailing) {
                    RoundedRectangle(cornerRadius: 17)
                        .fill(LinearGradient(colors: [.gray.opacity(0.5), .gray.opacity(0.28)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 215, height: 215)
                        .overlay { if let art { Image(uiImage: art).resizable().scaledToFill() } }
                        .clipShape(RoundedRectangle(cornerRadius: 17))
                        .shadow(color: .black.opacity(0.5), radius: 26, y: 12)
                    Circle()
                        .fill(Color(.systemGray5))
                        .frame(width: 108, height: 108)
                        .overlay(
                            Circle().fill(
                                AngularGradient(colors: [Color(.systemGray4), Color(.systemGray6), Color(.systemGray4)],
                                                center: .center))
                                .rotationEffect(.degrees(renderer.transportState == "PLAYING" ? Double(renderer.positionSeconds % 360) : 0))
                        )
                        .overlay(Circle().stroke(Color(.systemGray3), lineWidth: 5))
                        .overlay(Circle().fill(theme.ambientColor).frame(width: 30, height: 30))
                        .offset(x: 46)
                        .padding(.trailing, -12)
                }
                .padding(.top, 22)

                // 元信息
                VStack(spacing: 5) {
                    Text(player.currentTitle.isEmpty ? "未播放" : player.currentTitle)
                        .font(.title2.bold()).lineLimit(1)
                    Text([player.currentArtist, player.currentAlbum].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                }
                .padding(.top, 24)

                // 进度
                VStack(spacing: 5) {
                    Slider(
                        value: Binding(
                            get: { Double(renderer.positionSeconds) },
                            set: { v in Task { try? await renderer.seek(toSeconds: Int(v)) } }
                        ), in: 0...max(Double(renderer.durationSeconds), 1))
                    HStack {
                        Text(timeStr(renderer.positionSeconds))
                        Spacer()
                        Text("-" + timeStr(max(renderer.durationSeconds - renderer.positionSeconds, 0)))
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .padding(.horizontal, 26).padding(.top, 12)

                // 控制键
                HStack(spacing: 46) {
                    Button { Task { await player.previous() } } label: {
                        Image(systemName: "backward.fill").font(.system(size: 24))
                    }
                    Button {
                        Task { await player.togglePlayPause() }
                    } label: {
                        Image(systemName: renderer.transportState == "PLAYING" ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .frame(width: 68, height: 68)
                            .background(Circle().fill(.ultraThinMaterial))
                            .overlay(Circle().stroke(Color.primary.opacity(0.1), lineWidth: 1))
                            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    }
                    Button { Task { await player.next() } } label: {
                        Image(systemName: "forward.fill").font(.system(size: 24))
                    }
                }
                .padding(.top, 20)

                // 音量 / 队列
                HStack(spacing: 12) {
                    Image(systemName: "speaker.wave.1.fill").font(.system(size: 13))
                    Slider(
                        value: Binding(
                            get: { Double(renderer.volume) },
                            set: { v in Task { try? await renderer.setVolume(Int(v)) } }
                        ), in: 0...100)
                        .tint(.primary)
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 13))
                }
                .padding(.horizontal, 30).padding(.top, 20)

                HStack(spacing: 10) {
                    Button { } label: {
                        Label("队列 \(player.queue.count)", systemImage: "list.bullet")
                    }
                    Button { player.scheduleStop(afterMinutes: 30) } label: {
                        Label("定时 30min", systemImage: "timer")
                    }
                }
                .font(.caption)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Capsule().fill(.ultraThinMaterial))
                .padding(.top, 14)

                Spacer()
            }
        }
        .task(id: player.currentTitle) {
            volumeSlider = Double(renderer.volume)
        }
        .task {
            await renderer.refreshOnce()
        }
    }

    private func timeStr(_ s: Int) -> String {
        String(format: "%d:%02d", s / 60, s % 60)
    }
}
