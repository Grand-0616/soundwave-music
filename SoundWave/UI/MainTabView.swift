import SwiftUI

/// 主 Tab 结构：曲库 / 搜索 / 设置；迷你播放条全局悬浮
struct MainTabView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @State private var tab: Tab = .library
    @State private var showPlayer = false

    enum Tab { case library, search, settings }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                AlbumWallView(showPlayer: $showPlayer)
                    .tabItem { Label("曲库", systemImage: "music.note.house") }
                    .tag(Tab.library)
                SearchView()
                    .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                    .tag(Tab.search)
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape") }
                    .tag(Tab.settings)
            }
            .tint(.accentColor)

            if !player.currentTitle.isEmpty && !showPlayer {
                MiniPlayerBar(showPlayer: $showPlayer)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 56)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: player.currentTitle)
        .task {
            await library.loadLibrary()
        }
        .sheet(isPresented: $showPlayer) {
            PlayerView()
                .presentationDragIndicator(.hidden)
        }
    }
}

/// 迷你播放条：悬浮玻璃卡片 + 顶部进度线
struct MiniPlayerBar: View {
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @Binding var showPlayer: Bool
    @State private var art: UIImage?

    private var progress: Double {
        guard renderer.durationSeconds > 0 else { return 0 }
        return min(1, Double(renderer.positionSeconds) / Double(renderer.durationSeconds))
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(0, geo.size.width * progress), height: 2.5)
                    .animation(.linear(duration: 0.5), value: progress)
            }
            .frame(height: 2.5)

            HStack(spacing: 11) {
                // 封面缩略
                ZStack {
                    if let art {
                        Image(uiImage: art).resizable().scaledToFill()
                    } else {
                        LinearGradient(colors: [.indigo.opacity(0.55), .purple.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note").font(.system(size: 13, weight: .semibold)).foregroundColor(.white.opacity(0.9))
                    }
                }
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTitle.isEmpty ? "未播放" : player.currentTitle)
                        .font(.footnote.weight(.semibold)).lineLimit(1)
                    if !player.currentArtist.isEmpty {
                        Text(player.currentArtist)
                            .font(.caption2).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)

                Button {
                    Task { await player.previous() }
                } label: { Image(systemName: "backward.fill").font(.system(size: 14, weight: .semibold)) }
                .buttonStyle(.plain)

                Button {
                    Task { await player.togglePlayPause() }
                } label: {
                    Image(systemName: renderer.transportState == "PLAYING" ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.accentColor.opacity(0.18)))
                }
                .buttonStyle(.plain)

                Button {
                    Task { await player.next() }
                } label: { Image(systemName: "forward.fill").font(.system(size: 14, weight: .semibold)) }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.primary.opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .onTapGesture { showPlayer = true }
        .task(id: player.currentArtwork) {
            if let img = player.currentArtwork?.image(at: CGSize(width: 84, height: 84)) { art = img }
        }
    }
}
