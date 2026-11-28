import SwiftUI

/// 专辑详情页：曲目列表 + 一键推整张专辑到音箱
struct AlbumDetailView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var player: PlayerController
    @EnvironmentObject var renderer: MediaRenderer
    let album: MediaItem

    @State private var tracks: [MediaItem] = []
    @State private var loading = true
    @State private var art: UIImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom, spacing: 14) {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(LinearGradient(colors: [.gray.opacity(0.4), .gray.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 116, height: 116)
                        .overlay {
                            if let art { Image(uiImage: art).resizable().scaledToFill() }
                            else { Image(systemName: "music.note").font(.system(size: 30)).foregroundColor(.secondary) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(album.title).font(.title3.bold()).lineLimit(2)
                        if let a = album.artist { Text(a).font(.subheadline).foregroundColor(.secondary) }
                        Text("\(tracks.count) 首曲目").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal)

                HStack(spacing: 10) {
                    Button {
                        Task { await player.play(tracks, startIndex: 0) }
                    } label: {
                        Label("在音箱上播放", systemImage: "play.fill")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.accentColor))
                            .foregroundColor(appearanceForeground)
                    }
                    Button {
                        Task { await player.play(tracks.shuffled(), startIndex: 0) }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 48, height: 44)
                            .background(Capsule().fill(Color(.secondarySystemBackground)))
                    }
                }
                .padding(.horizontal)

                if loading {
                    ProgressView().padding(.top, 30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            SongRow(item: track, index: idx, playlist: tracks)
                        }
                    }
                }
            }
            .padding(.top, 8).padding(.bottom, 120)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            tracks = await library.tracks(album: album)
            loading = false
            if let u = album.albumArtURI, let url = URL(string: u),
               let (data, _) = try? await URLSession.shared.data(from: url) {
                art = UIImage(data: data)
            }
        }
    }

    private var appearanceForeground: Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? .black : .black
        })
    }
}
