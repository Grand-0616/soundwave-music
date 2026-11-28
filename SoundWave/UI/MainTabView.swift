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
            // 迷你播放条
            VStack(spacing: 0) {
                if !player.currentTitle.isEmpty {
                    MiniPlayerBar(showPlayer: $showPlayer)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 52)
                }
            }
        }
        .task {
            await library.loadLibrary()
        }
        .sheet(isPresented: $showPlayer) {
            PlayerView()
        }
    }
}

/// 迷你播放条：毛玻璃卡片
struct MiniPlayerBar: View {
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @Binding var showPlayer: Bool

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [.gray.opacity(0.5), .gray.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 38, height: 38)
                .overlay(Image(systemName: "music.note").font(.system(size: 14)).foregroundColor(.secondary))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTitle.isEmpty ? "未播放" : player.currentTitle)
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                Text(player.currentArtist)
                    .font(.caption2).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            Button {
                Task { await player.previous() }
            } label: { Image(systemName: "backward.fill").font(.system(size: 15)) }
            Button {
                Task { await player.togglePlayPause() }
            } label: {
                Image(systemName: renderer.transportState == "PLAYING" ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.16)))
            }
            Button {
                Task { await player.next() }
            } label: { Image(systemName: "forward.fill").font(.system(size: 15)) }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17))
        .onTapGesture { showPlayer = true }
    }
}
