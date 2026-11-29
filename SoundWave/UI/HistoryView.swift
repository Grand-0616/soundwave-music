import SwiftUI

/// 播放历史：最近播放歌曲列表
struct HistoryView: View {
    @EnvironmentObject var player: PlayerController
    @ObservedObject var fav = FavoritesStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(fav.history.enumerated()), id: \.element.id) { idx, item in
                        SongRow(item: item, index: idx, playlist: fav.history, showIndex: false)
                    }
                    if fav.history.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 36)).foregroundColor(.secondary.opacity(0.5))
                            Text("还没有播放记录").font(.subheadline).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 60)
                    }
                }
                .padding(.bottom, 40)
            }
            .background(LinearGradient(colors: [Color(.systemBackground), Color(.systemGroupedBackground)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("最近播放")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !fav.history.isEmpty {
                        Button(role: .destructive) { fav.clearHistory() } label: { Label("清空", systemImage: "trash") }
                    }
                }
            }
        }
    }
}
