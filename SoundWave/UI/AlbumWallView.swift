import SwiftUI

/// 首页：大标题 + 横向推荐 + 封面墙（专辑 / 艺术家 / 歌曲）
struct AlbumWallView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var renderer: MediaRenderer
    @EnvironmentObject var player: PlayerController
    @Binding var showPlayer: Bool
    @State private var section: Section = .albums

    enum Section: String, CaseIterable { case albums = "专辑", artists = "艺术家", songs = "歌曲" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let err = library.lastError {
                        Label(err, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if library.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    } else if library.albums.isEmpty && library.lastError == nil {
                        emptyState
                    } else {
                        // 横向推荐位（曲库前 10 张专辑）
                        if section == .albums && library.albums.count > 3 {
                            hScroll
                        }
                        picker
                        switch section {
                        case .albums: albumGrid
                        case .artists: artistList
                        case .songs: songList
                        }
                    }
                }
                .padding(.bottom, 130)
            }
            .background(bgGradient.ignoresSafeArea())
            .refreshable { await library.loadLibrary() }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        NavigationLink { FavoritesView() } label: { Label("收藏", systemImage: "heart") }
                        NavigationLink { HistoryView() } label: { Label("最近播放", systemImage: "clock.arrow.circlepath") }
                        NavigationLink { PlaylistsView() } label: { Label("歌单", systemImage: "list.bullet.rectangle") }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 22))
                    }
                }
            }
        }
    }

    private var bgGradient: some View {
        LinearGradient(
            colors: [Color(.systemBackground), Color(.systemGroupedBackground)],
            startPoint: .top, endPoint: .bottom)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("曲库").font(.system(size: 32, weight: .heavy, design: .rounded))
                Spacer()
                // 音箱状态徽章
                HStack(spacing: 5) {
                    Circle()
                        .fill(renderer.transportState == "PLAYING" ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(renderer.transportState == "PLAYING" ? "播放中" : "待机")
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(.ultraThinMaterial))
            }
            Text("\(library.albums.count) 张专辑 · \(library.allSongs.count) 首歌曲 · \(renderer.transportState == "PLAYING" ? "立体声组合" : "华为 Sound")")
                .font(.subheadline).foregroundColor(.secondary)
        }
        .padding(.horizontal)
        .padding(.top, 6)
    }

    private var hScroll: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("继续收听")
                .font(.headline).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(library.albums.prefix(10)) { album in
                        NavigationLink(value: album) {
                            HeroAlbumCard(item: album)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var picker: some View {
        HStack(spacing: 0) {
            ForEach(Section.allCases, id: \.self) { s in
                Button {
                    withAnimation(.snappy) { section = s }
                } label: {
                    Text(s.rawValue)
                        .font(.subheadline.weight(section == s ? .bold : .medium))
                        .foregroundColor(section == s ? .white : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            ZStack {
                                if section == s {
                                    Capsule().fill(Color.accentColor)
                                        .shadow(color: Color.accentColor.opacity(0.35), radius: 6, y: 2)
                                }
                            }
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color(.systemFill).opacity(0.5)))
        .padding(.horizontal)
    }

    private var albumGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 18) {
            ForEach(library.albums) { album in
                NavigationLink(value: album) {
                    AlbumCoverCell(item: album, large: true)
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
        LazyVStack(alignment: .leading, spacing: 2, pinnedViews: []) {
            ForEach(library.artists) { a in
                NavigationLink(value: a) {
                    HStack(spacing: 13) {
                        ZStack {
                            Circle().fill(LinearGradient(colors: [Color.purple.opacity(0.3), Color.indigo.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            Image(systemName: "person.crop.circle").font(.system(size: 17)).foregroundColor(.secondary)
                        }
                        .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.title).font(.subheadline.weight(.medium))
                            Text("艺术家").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                    .padding(.horizontal).padding(.vertical, 7)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var songList: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(library.allSongs.enumerated()), id: \.element.id) { idx, song in
                SongRow(item: song, index: idx, playlist: library.allSongs, showIndex: true)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 44)).foregroundColor(.secondary.opacity(0.6))
            Text("还没有曲库").font(.headline)
            Text("去 设置 → 设备管理 扫描或添加\n你的 DLNA 媒体服务器")
                .font(.subheadline).foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 90)
    }
}

/// 横向推荐大卡
struct HeroAlbumCard: View {
    let item: MediaItem
    @State private var img: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArtworkView(img: $img, uri: item.albumArtURI, corner: 12)
                .frame(width: 150, height: 150)
                .shadow(color: .black.opacity(0.22), radius: 9, y: 5)
            Text(item.title)
                .font(.footnote.weight(.semibold)).lineLimit(1)
                .frame(width: 150, alignment: .leading)
            if let a = item.artist, !a.isEmpty {
                Text(a).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                    .frame(width: 150, alignment: .leading)
            }
        }
    }
}

/// 专辑封面格子
struct AlbumCoverCell: View {
    let item: MediaItem
    var large: Bool = false
    @State private var img: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(img: $img, uri: item.albumArtURI, corner: 12)
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.16), radius: 6, y: 4)
            Text(item.title)
                .font(large ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                .lineLimit(1)
            if large, let a = item.artist, !a.isEmpty {
                Text(a).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
    }
}

/// 通用封面视图：图片或渐变占位（按标题哈希取色）
struct ArtworkView: View {
    @Binding var img: UIImage?
    let uri: String?
    var corner: CGFloat = 12

    private var placeholderColors: [Color] {
        var h = 0
        for c in (uri ?? "x").unicodeScalars { h = (h &* 31 &+ Int(c.value)) & 0xFFFFFF }
        let hue = Double(h % 360) / 360
        return [Color(hue: hue, saturation: 0.38, brightness: 0.55),
                Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.32, brightness: 0.40)]
    }

    var body: some View {
        ZStack {
            if let img {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                LinearGradient(colors: placeholderColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .task(id: uri) {
            guard let u = uri, img == nil, let url = URL(string: u) else { return }
            if let (data, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: data) {
                withAnimation(.easeOut(duration: 0.25)) { img = i }
            }
        }
    }
}

/// 歌曲行
struct SongRow: View {
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    @ObservedObject var fav = FavoritesStore.shared
    let item: MediaItem
    let index: Int
    let playlist: [MediaItem]
    var showIndex: Bool = false
    /// 多选模式下显示勾选框（nil = 正常单选点击播放）
    var selection: Binding<Set<String>>? = nil
    @State private var img: UIImage?

    private var isCurrent: Bool {
        player.currentIndex < player.queue.count && player.queue[player.currentIndex].id == item.id
    }
    private var isFav: Bool { fav.favoriteSongIDs.contains(item.id) }

    var body: some View {
        HStack(spacing: 12) {
            if let sel = selection {
                Button {
                    if sel.wrappedValue.contains(item.id) { sel.wrappedValue.remove(item.id) } else { sel.wrappedValue.insert(item.id) }
                } label: {
                    Image(systemName: sel.wrappedValue.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(sel.wrappedValue.contains(item.id) ? .accentColor : .secondary)
                        .frame(width: 26, alignment: .trailing)
                }
                .buttonStyle(.plain)
            } else if showIndex {
                Text("\(index + 1)")
                    .font(.callout.monospacedDigit())
                    .foregroundColor(isCurrent ? .accentColor : .secondary)
                    .frame(width: 26, alignment: .trailing)
            } else {
                ArtworkView(img: $img, uri: item.albumArtURI, corner: 7)
                    .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.title).font(.subheadline.weight(isCurrent ? .bold : .regular))
                        .foregroundColor(isCurrent ? .accentColor : .primary).lineLimit(1)
                    if isFav {
                        Image(systemName: "heart.fill").font(.system(size: 11)).foregroundColor(.red).lineLimit(1)
                    }
                }
                if let a = item.artist, !a.isEmpty {
                    Text(a).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if isCurrent && renderer.transportState == "PLAYING" {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1).fill(Color.accentColor)
                            .frame(width: 2.5, height: [7, 11, 5][i])
                            .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.18), value: renderer.positionSeconds)
                    }
                }
            } else if let d = item.duration {
                Text(formatDuration(d)).font(.caption.monospacedDigit()).foregroundColor(.secondary)
            }
            if selection == nil {
                Menu {
                    Button { Task { await player.play(playlist, startIndex: index) } } label: {
                        Label("播放", systemImage: "play")
                    }
                    Button { Task { await player.insertNext(item) } } label: {
                        Label("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                    Button { fav.toggleFavoriteSong(item) } label: {
                        Label(isFav ? "取消收藏" : "收藏", systemImage: "heart")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 26, height: 26)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let sel = selection {
                if sel.wrappedValue.contains(item.id) { sel.wrappedValue.remove(item.id) } else { sel.wrappedValue.insert(item.id) }
            } else {
                Task { await player.play(playlist, startIndex: index) }
            }
        }
        .padding(.horizontal).padding(.vertical, 6)
    }

    private func formatDuration(_ d: String) -> String {
        let parts = d.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return d }
        let m = Int(parts[parts.count - 2]) ?? 0
        let s = (Int(parts[parts.count - 1].prefix(2)) ?? 0)
        return String(format: "%d:%02d", m, s)
    }
}
