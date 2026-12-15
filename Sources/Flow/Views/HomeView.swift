import SwiftUI

/// Landing page: greeting, big shortcuts, playlists as cards, recent albums.
struct HomeView: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header
                quickTiles
                playlistsSection
                if !model.recentlyAddedAlbums.isEmpty { recentSection }
                if !model.mostPlayed.isEmpty { onRepeatSection }
            }
            .padding(.horizontal, 24)
            .padding(.top, 44)
            .padding(.bottom, 96)
        }
        .scrollIndicators(.never)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(greeting)
                    .font(.system(size: 26, weight: .bold))
                Text("\(model.tracks.count) songs · \(model.sidebarRoots.count) playlists")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.perform(.shuffleMainPlaylist)
            } label: {
                Label("Shuffle \(model.settings.mainPlaylist)", systemImage: "shuffle")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(model.palette.accentColor, in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        case 18..<23: "Good evening"
        default: "Good night"
        }
    }

    // MARK: Quick tiles (Spotify-style 2-row grid)

    private var quickTiles: some View {
        let picks = Array(model.sidebarRoots.filter { !$0.isFolder }.prefix(8))
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) {
            ForEach(picks) { playlist in
                QuickTile(model: model, playlist: playlist)
            }
        }
    }

    // MARK: Playlists

    private var playlistsSection: some View {
        let all = model.sidebarRoots.flatMap { root in
            root.isFolder ? (model.sidebarChildren[root.id] ?? []) : [root]
        }
        return Section(title: "Your Playlists") {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(all) { playlist in
                        PlaylistCard(model: model, playlist: playlist)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
        }
    }

    // MARK: Recently added

    private var recentSection: some View {
        Section(title: "Recently Added") {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(model.recentlyAddedAlbums) { track in
                        AlbumCard(model: model, track: track)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
        }
    }

    // MARK: On repeat

    private var onRepeatSection: some View {
        Section(title: "On Repeat") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 8)], spacing: 4) {
                ForEach(Array(model.mostPlayed.enumerated()), id: \.element.id) { index, track in
                    OnRepeatRow(model: model, track: track, rank: index + 1)
                }
            }
        }
    }

    private struct Section<Content: View>: View {
        let title: String
        @ViewBuilder let content: () -> Content

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 17, weight: .semibold))
                content()
            }
        }
    }
}

// MARK: - Cards

/// Compact tile: cover + name, with a play button on hover.
private struct QuickTile: View {
    let model: AppModel
    let playlist: Playlist
    @State private var hovering = false

    var body: some View {
        Button { model.route = .playlist(playlist.id) } label: {
            HStack(spacing: 12) {
                PlaylistCover(model: model, playlist: playlist, size: 44)
                Text(playlist.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if hovering {
                    PlayBubble(model: model, size: 28) {
                        Task { await model.play(playlist: playlist, shuffled: model.player.shuffle) }
                    }
                    .transition(.opacity)
                }
            }
            .padding(5)
            .padding(.trailing, 6)
            .background(.white.opacity(hovering ? 0.11 : 0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Large playlist card.
private struct PlaylistCard: View {
    let model: AppModel
    let playlist: Playlist
    @State private var hovering = false

    var body: some View {
        Button { model.route = .playlist(playlist.id) } label: {
            VStack(alignment: .leading, spacing: 8) {
                PlaylistCover(model: model, playlist: playlist, size: 140)
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                    .overlay(alignment: .bottomTrailing) {
                        if hovering {
                            PlayBubble(model: model, size: 34) {
                                Task { await model.play(playlist: playlist, shuffled: model.player.shuffle) }
                            }
                            .padding(8)
                            .transition(.opacity)
                        }
                    }
                Text(playlist.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(playlist.trackIDs.count) songs").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 140)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

private struct AlbumCard: View {
    let model: AppModel
    let track: Track
    @State private var hovering = false

    var body: some View {
        Button { Task { await model.playFromLibrary(trackID: track.id) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                TrackArtwork(model: model, track: track, size: 124, cornerRadius: 8)
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                    .overlay {
                        if hovering {
                            Image(systemName: "play.fill")
                                .font(.title3)
                                .foregroundStyle(.white)
                                .frame(width: 124, height: 124)
                                .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .transition(.opacity)
                        }
                    }
                Text(track.album.isEmpty ? track.name : track.album)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 124)
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

private struct OnRepeatRow: View {
    let model: AppModel
    let track: Track
    let rank: Int
    @State private var hovering = false

    var body: some View {
        Button { Task { await model.playFromLibrary(trackID: track.id) } } label: {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                TrackArtwork(model: model, track: track, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text("\(track.playCount) plays").font(.caption).foregroundStyle(.tertiary).monospacedDigit()
            }
            .padding(6)
            .background(.white.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}

/// Accent-coloured round play button.
struct PlayBubble: View {
    let model: AppModel
    var size: CGFloat = 44
    var symbol = "play.fill"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).offset(x: symbol == "play.fill" ? size * 0.03 : 0)
        }
        .buttonStyle(RoundButtonStyle(size: size, fill: model.palette.accentColor, foreground: .black))
    }
}
