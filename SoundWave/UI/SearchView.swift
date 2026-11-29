import SwiftUI

/// 搜索页：胶囊搜索 + 搜索历史 + 分组结果
struct SearchView: View {
    @EnvironmentObject var library: LibraryStore
    @ObservedObject var fav = FavoritesStore.shared
    @State private var text = ""
    @State private var results: (songs: [MediaItem], albums: [MediaItem], artists: [MediaItem]) = ([], [], [])

    private func runSearch() {
        let q = text
        Task { @MainActor in
            results = await library.search(q)
            if !q.isEmpty { fav.recordSearch(q) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if text.isEmpty {
                    if fav.searchHistory.isEmpty {
                        emptyHint
                    } else {
                        searchHistorySection
                    }
                } else if results.songs.isEmpty && results.albums.isEmpty && results.artists.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36)).foregroundColor(.secondary.opacity(0.5))
                        Text("没有找到 “\(text)”").font(.subheadline).foregroundColor(.secondary)
                    }
                    .padding(.top, 100)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        if let best = results.songs.first {
                            sectionTitle("最佳匹配")
                            topResultCard(best)
                        }
                        if !results.albums.isEmpty {
                            sectionTitle("专辑")
                            VStack(spacing: 0) {
                                ForEach(results.albums) { album in
                                    NavigationLink(value: album) {
                                        HStack(spacing: 12) {
                                            AlbumCoverCell(item: album).frame(width: 68, alignment: .leading)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                                if let a = album.artist { Text("专辑 · \(a)").font(.caption).foregroundColor(.secondary).lineLimit(1) }
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                                        }
                                        .padding(.horizontal).padding(.vertical, 5)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !results.artists.isEmpty {
                            sectionTitle("艺术家")
                            VStack(spacing: 0) {
                                ForEach(results.artists) { a in
                                    HStack(spacing: 12) {
                                        ZStack {
                                            Circle().fill(LinearGradient(colors: [.purple.opacity(0.3), .indigo.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                            Image(systemName: "person.crop.circle").font(.system(size: 17)).foregroundColor(.secondary)
                                        }
                                        .frame(width: 44, height: 44)
                                        Text(a.title).font(.subheadline)
                                        Spacer()
                                    }
                                    .padding(.horizontal).padding(.vertical, 6)
                                }
                            }
                        }
                        if !results.songs.isEmpty {
                            sectionTitle("歌曲")
                            LazyVStack(spacing: 0) {
                                ForEach(Array(results.songs.enumerated()), id: \.element.id) { idx, s in
                                    SongRow(item: s, index: idx, playlist: results.songs)
                                }
                            }
                        }
                    }
                    .padding(.top, 8).padding(.bottom, 130)
                }
            }
            .background(Color(.systemBackground).ignoresSafeArea())
            .searchable(text: $text, prompt: "歌曲 / 专辑 / 艺术家")
            .onChange(of: text) { _, _ in runSearch() }
            .onAppear { runSearch() }
            .navigationTitle("搜索")
            .navigationDestination(for: MediaItem.self) { album in
                AlbumDetailView(album: album)
            }
        }
    }

    private var searchHistorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近搜索").font(.headline)
                Spacer()
                Button(role: .destructive) { fav.clearSearchHistory() } label: {
                    Label("清空", systemImage: "trash")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal)
            LazyVStack(spacing: 0) {
                ForEach(fav.searchHistory, id: \.self) { term in
                    Button {
                        text = term
                        runSearch()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                            Text(term)
                                .font(.subheadline)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary.opacity(0.4))
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 130)
    }

    private var emptyHint: some View {
        VStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 40)).foregroundColor(.secondary.opacity(0.5))
            Text("搜索你的曲库").font(.headline)
            Text("输入歌名、专辑或艺术家").font(.subheadline).foregroundColor(.secondary)
        }
        .padding(.top, 120)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.headline).padding(.horizontal)
    }

    private func topResultCard(_ song: MediaItem) -> some View {
        SongRow(item: song, index: 0, playlist: results.songs)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.systemGray6).opacity(0.6))
                    .padding(.horizontal, 8))
    }
}
