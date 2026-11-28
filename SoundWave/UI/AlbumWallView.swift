import SwiftUI

/// 首页封面墙：专辑 / 艺术家 / 歌曲 三 tab
struct AlbumWallView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var renderer: MediaRenderer
    @Binding var showPlayer: Bool
    @State private var section: Section = .albums

    enum Section: String, CaseIterable { case albums = "专辑", artists = "艺术家", songs = "歌曲" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    header
                    picker
                    if library.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    } else if library.albums.isEmpty && library.lastError == nil {
                        emptyState
                    } else {
                        switch section {
                        case .albums: albumGrid
                        case .artists: artistList
                        case .songs: songList
                        }
                    }
                }
                .padding(.bottom, 120)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .refreshable { await library.loadLibrary() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("我的曲库").font(.title.bold())
            HStack(spacing: 5) {
                Circle().fill(renderer.transportState == "PLAYING" ? Color.green : Color.orange).frame(width: 6, height: 6)
                Text("fnos NAS · \(library.albums.count) 张专辑 · 立体声组合")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private var picker: some View {
        HStack(spacing: 16) {
            ForEach(Section.allCases, id: \.self) { s in
                Button {
                    withAnimation { section = s }
                } label: {
                    Text(s.rawValue)
                        .font(.subheadline.weight(section == s ? .bold : .regular))
                        .foregroundColor(section == s ? .primary : .secondary)
                        .overlay(alignment: .bottom) {
                            if section == s {
                                Capsule().fill(.primary).frame(width: 18, height: 3).offset(y: 5)
                            }
                        }
                }
            }
            Spacer()
        }
        .padding(.horizontal)
    }

    private var albumGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 10)], spacing: 10) {
            ForEach(library.albums) { album in
                NavigationLink(value: album) {
                    AlbumCoverCell(item: album)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
        .navigationDestination(for: MediaItem.self) { album in
            AlbumDetailView(album: album)
        }
    }

    private var artistList: some View {
        VStack(spacing: 0) {
            ForEach(library.artists) { a in
                NavigationLink(value: a) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.25)).frame(width: 44, height: 44)
                            .overlay(Image(systemName: "person.crop.circle").foregroundColor(.secondary))
                        Text(a.title).font(.subheadline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.horizontal).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var songList: some View {
        VStack(spacing: 0) {
            ForEach(Array(library.allSongs.enumerated()), id: \.element.id) { idx, song in
                SongRow(item: song, index: idx, playlist: library.allSongs)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.icloud").font(.system(size: 40)).foregroundColor(.secondary)
            Text("未配置 NAS 曲库").font(.headline)
            Text("去 设置 → NAS 曲库 填入 DLNA 服务地址")
                .font(.subheadline).foregroundColor(.secondary)
        }
        .padding(.top, 100)
    }
}

/// 专辑封面格子
struct AlbumCoverCell: View {
    let item: MediaItem
    @State private var img: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            RoundedRectangle(cornerRadius: 11)
                .fill(LinearGradient(colors: [Color.gray.opacity(0.35), Color.gray.opacity(0.18)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let img {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").font(.system(size: 20)).foregroundColor(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11))
            Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .task(id: item.albumArtURI) {
            guard let u = item.albumArtURI, let url = URL(string: u) else { return }
            if let (data, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: data) {
                img = i
            }
        }
    }
}

/// 歌曲行
struct SongRow: View {
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    let item: MediaItem
    let index: Int
    let playlist: [MediaItem]
    @State private var img: UIImage?

    private var isCurrent: Bool {
        player.currentIndex < player.queue.count && player.queue[player.currentIndex].id == item.id
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.gray.opacity(0.22)).frame(width: 34, height: 34)
                .overlay {
                    if let img { Image(uiImage: img).resizable().scaledToFill() }
                    else { Image(systemName: "music.note").font(.system(size: 12)).foregroundColor(.secondary) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(isCurrent ? .bold : .regular))
                    .foregroundColor(isCurrent ? .accentColor : .primary).lineLimit(1)
                if let a = item.artist, !a.isEmpty {
                    Text(a).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if isCurrent && renderer.transportState == "PLAYING" {
                HStack(spacing: 2) {
                    ForEach(0..<3) { i in
                        RoundedRectangle(cornerRadius: 1).fill(Color.accentColor)
                            .frame(width: 2.5, height: [7, 11, 5][i])
                    }
                }
            } else if let d = item.duration {
                Text(formatDuration(d)).font(.caption).foregroundColor(.secondary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { Task { await player.play(playlist, startIndex: index) } }
        .padding(.horizontal).padding(.vertical, 5)
        .task(id: item.albumArtURI) {
            guard let u = item.albumArtURI, let url = URL(string: u) else { return }
            if let (data, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: data) {
                img = i
            }
        }
    }

    private func formatDuration(_ d: String) -> String {
        // "0:03:41.000" → 3:41
        let parts = d.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return d }
        let m = Int(parts[parts.count - 2]) ?? 0
        let s = (Int(parts[parts.count - 1].prefix(2)) ?? 0)
        return String(format: "%d:%02d", m, s)
    }
}
