import SwiftUI

/// 收藏页：收藏歌曲 + 收藏专辑（两个分区）
struct FavoritesView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerController
    @ObservedObject var fav = FavoritesStore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("收藏歌曲 · \(fav.favoriteSongs(in: library.allSongs).count)")
                            .font(.headline)
                        if fav.favoriteSongs(in: library.allSongs).isEmpty {
                            emptyRow("还没有收藏的歌曲", "在歌曲列表点 ♥ 收藏")
                        } else {
                            songRows(fav.favoriteSongs(in: library.allSongs))
                        }
                    }
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("收藏专辑 · \(fav.favoriteAlbums(in: library.albums).count)")
                            .font(.headline)
                        if fav.favoriteAlbums(in: library.albums).isEmpty {
                            emptyRow("还没有收藏的专辑", "在专辑页点 ♥ 收藏")
                        } else {
                            albumGrid(fav.favoriteAlbums(in: library.albums))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 40)
                }
            }
            .background(LinearGradient(colors: [Color(.systemBackground), Color(.systemGroupedBackground)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("收藏")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private func songRows(_ songs: [MediaItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { idx, item in
                SongRow(item: item, index: idx, playlist: songs, showIndex: true)
            }
        }
    }

    private func albumGrid(_ albums: [MediaItem]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2)) {
            ForEach(albums) { album in
                NavigationLink(value: album) {
                    AlbumCoverCell(item: album)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func emptyRow(_ t: String, _ s: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "heart.slash").font(.system(size: 34)).foregroundColor(.secondary.opacity(0.5))
            Text(t).font(.subheadline).foregroundColor(.secondary)
            Text(s).font(.caption).foregroundColor(.secondary.opacity(0.6))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24)
    }
}
