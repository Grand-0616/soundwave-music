import SwiftUI

/// 专辑详情页：模糊封面头图 + 悬浮操作条 + 曲目列表（排序/多选/收藏）
struct AlbumDetailView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @ObservedObject var fav = FavoritesStore.shared
    let album: MediaItem

    @State private var tracks: [MediaItem] = []
    @State private var loading = true
    @State private var art: UIImage?
    @State private var sortMode: SortMode = .default
    @State private var multiSelect = false
    @State private var selection: Set<String> = []

    enum SortMode: String, CaseIterable {
        case `default` = "默认"
        case byTitle = "按标题"
        case byArtist = "按歌手"
        case byDuration = "按时长"
    }

    private var sortedTracks: [MediaItem] {
        switch sortMode {
        case .default: return tracks
        case .byTitle: return tracks.sorted { $0.title < $1.title }
        case .byArtist: return tracks.sorted { ($0.artist ?? "") < ($1.artist ?? "") }
        case .byDuration:
            return tracks.sorted { durationSeconds($0) > durationSeconds($1) }
        }
    }

    private func durationSeconds(_ m: MediaItem) -> Int {
        let parts = (m.duration ?? "").split(separator: ":").compactMap { Int($0.prefix(2)) }
        guard parts.count >= 2 else { return 0 }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        return parts[parts.count - 2] * 60 + parts[parts.count - 1]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // 头图区：模糊背景 + 封面 + 标题
                ZStack(alignment: .bottomLeading) {
                    GeometryReader { geo in
                        Group {
                            if let art {
                                Image(uiImage: art).resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .blur(radius: 40).opacity(0.55)
                            } else {
                                LinearGradient(colors: [.indigo.opacity(0.35), .purple.opacity(0.2)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                        }
                        .overlay(LinearGradient(colors: [.clear, Color(.systemBackground).opacity(0.9)],
                                                startPoint: .center, endPoint: .bottom))
                        .clipped()
                    }
                    .frame(height: 300)
                    .ignoresSafeArea(edges: .top)

                    HStack(alignment: .bottom, spacing: 16) {
                        ArtworkView(img: $art, uri: album.albumArtURI, corner: 14)
                            .frame(width: 132, height: 132)
                            .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(album.title).font(.title2.bold()).lineLimit(2)
                            if let a = album.artist {
                                Text(a).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                            }
                            Text("专辑 · \(tracks.count) 首")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 12)
                }
                .frame(height: 300)

                // 播放操作条
                HStack(spacing: 12) {
                    Button {
                        Task { await player.play(sortedTracks, startIndex: 0) }
                    } label: {
                        Label("播放", systemImage: "play.fill")
                            .font(.subheadline.bold())
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                Capsule().fill(
                                    LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.75)],
                                                   startPoint: .leading, endPoint: .trailing)))
                            .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 5)
                    }
                    Button {
                        Task { await player.play(sortedTracks.shuffled(), startIndex: 0) }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .frame(width: 54, height: 48)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                    Button {
                        fav.toggleFavoriteAlbum(album)
                    } label: {
                        Image(systemName: fav.isFavoriteAlbum(album.id) ? "heart.fill" : "heart")
                            .font(.system(size: 18))
                            .foregroundColor(fav.isFavoriteAlbum(album.id) ? .red : .accentColor)
                            .frame(width: 54, height: 48)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                    if multiSelect, !selection.isEmpty {
                        Button {
                            let sel = tracks.filter { selection.contains($0.id) }
                            Task { await player.play(sel, startIndex: 0) }
                            selection.removeAll()
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(.accentColor)
                                .frame(width: 54, height: 48)
                                .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        }
                    }
                    if let d = totalDuration {
                        Text(d).font(.caption.monospacedDigit()).foregroundColor(.secondary).padding(.trailing, 6)
                    }
                }
                .padding(.horizontal)

                // 排序/多选条
                HStack(spacing: 8) {
                    Menu {
                        ForEach(SortMode.allCases, id: \.self) { m in
                            Button(m.rawValue) { sortMode = m }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down").font(.system(size: 12))
                            Text(sortMode.rawValue).font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color(.systemFill).opacity(0.6)))
                    }
                    Button {
                        multiSelect.toggle()
                        if !multiSelect { selection.removeAll() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: multiSelect ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12))
                            Text("多选").font(.caption.weight(.semibold))
                        }
                        .foregroundColor(multiSelect ? .accentColor : .secondary)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color(.systemFill).opacity(0.6)))
                    }
                    if multiSelect {
                        Text("已选 \(selection.count)").font(.caption).foregroundColor(.accentColor)
                    }
                    Spacer()
                }
                .padding(.horizontal)

                if loading {
                    ProgressView().padding(.top, 30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sortedTracks.enumerated()), id: \.element.id) { idx, track in
                            SongRow(item: track, index: idx, playlist: sortedTracks, showIndex: true,
                                    selection: multiSelect ? $selection : nil)
                        }
                    }
                }
            }
            .padding(.bottom, 130)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            tracks = await library.tracks(album: album)
            loading = false
        }
    }

    private var totalDuration: String? {
        guard !tracks.isEmpty else { return nil }
        let total = tracks.compactMap { durationSeconds($0) }.reduce(0, +)
        guard total > 0 else { return nil }
        return total >= 3600 ? String(format: "%d小时%02d分", total / 3600, (total % 3600) / 60)
                             : String(format: "%d分钟", total / 60)
    }
}
