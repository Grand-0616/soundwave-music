import SwiftUI

/// 自建歌单：新建/重命名/删除/加入歌曲
struct PlaylistsView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerController
    @ObservedObject var fav = FavoritesStore.shared
    @State private var showCreate = false
    @State private var editing: FavoritesStore.Playlist?

    var body: some View {
        NavigationStack {
            List {
                ForEach(fav.playlists) { pl in
                    playlistRow(pl)
                }
                if fav.playlists.isEmpty {
                    Text("还没有歌单").font(.subheadline).foregroundColor(.secondary)
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("我的歌单")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showCreate.toggle() } label: { Label("新建", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $showCreate) {
                NameSheet(title: "新建歌单", initial: "", onConfirm: { name in
                    if !name.isEmpty { fav.createPlaylist(name: name) }
                    showCreate = false
                })
            }
            .sheet(item: $editing) { pl in
                NameSheet(title: "重命名歌单", initial: pl.name, onConfirm: { name in
                    fav.renamePlaylist(pl, name: name)
                    editing = nil
                })
            }
        }
    }

    private func playlistRow(_ pl: FavoritesStore.Playlist) -> some View {
        let songs = fav.itemsOf(pl, in: library.allSongs)
        return DisclosureGroup(isExpanded: editing?.id == pl.id) {
            if songs.isEmpty {
                Text("暂无歌曲").font(.caption).foregroundColor(.secondary).padding(.vertical, 4)
            } else {
                ForEach(Array(songs.enumerated()), id: \.element.id) { idx, item in
                    SongRow(item: item, index: idx, playlist: songs, showIndex: true)
                        .swipeActions {
                            Button(role: .destructive) { fav.removeFromPlaylist(pl, itemID: item.id) } label: { Label("移除", systemImage: "minus.circle") }
                        }
                }
            }
        } header: {
            HStack {
                Text(pl.name)
                Spacer()
                Text("\(pl.itemIDs.count) 首").font(.caption).foregroundColor(.secondary)
            }
        }
        .swipeActions {
            Button { editing = pl } label: { Label("重命名", systemImage: "pencil") }
            Button(role: .destructive) { fav.deletePlaylist(pl) } label: { Label("删除", systemImage: "trash") }
        }
    }
}

private struct NameSheet: View {