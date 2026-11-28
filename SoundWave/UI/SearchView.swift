import SwiftUI

/// 搜索页：歌曲 / 专辑 / 艺术家分组
struct SearchView: View {
    @EnvironmentObject var library: LibraryStore
    @State private var text = ""

    private var results: (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) {
        library.search(text)
    }

    var body: some View {
        NavigationStack {
            List {
                if text.isEmpty {
                    Section {
                        Label("输入关键词搜索歌曲、专辑、艺术家", systemImage: "magnifyingglass")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                } else {
                    if let best = results.songs.first {
                        Section("最佳匹配") {
                            SongRow(item: best, index: 0, playlist: results.songs)
                                .listRowBackground(Color(.systemGroupedBackground))
                        }
                    }
                    if !results.albums.isEmpty {
                        Section("专辑") {
                            ForEach(results.albums) { album in
                                NavigationLink(value: album) {
                                    HStack(spacing: 10) {
                                        AlbumCoverCell(item: album).frame(width: 90)
                                        VStack(alignment: .leading) {
                                            Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                            if let a = album.artist { Text(a).font(.caption).foregroundColor(.secondary) }
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                    if !results.artists.isEmpty {
                        Section("艺术家") {
                            ForEach(results.artists) { a in
                                Label(a.title, systemImage: "person.crop.circle")
                                    .font(.subheadline)
                            }
                        }
                    }
                    if !results.songs.isEmpty {
                        Section("歌曲") {
                            ForEach(Array(results.songs.enumerated()), id: \.element.id) { idx, s in
                                SongRow(item: s, index: idx, playlist: results.songs)
                                    .listRowBackground(Color(.systemGroupedBackground))
                            }
                        }
                    }
                    if results.songs.isEmpty && results.albums.isEmpty && results.artists.isEmpty {
                        Section { Label("没有结果", systemImage: "questionmark.circle").foregroundColor(.secondary) }
                    }
                }
            }
            .searchable(text: $text, prompt: "歌曲 / 专辑 / 艺术家")
            .navigationTitle("搜索")
            .navigationDestination(for: MediaItem.self) { album in
                AlbumDetailView(album: album)
            }
        }
    }
}
