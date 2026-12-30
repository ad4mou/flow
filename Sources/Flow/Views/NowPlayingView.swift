import SwiftUI

/// Full-window Now Playing (⌘P): huge glowing artwork that breathes with the
/// music, big controls, and what's up next.
struct NowPlayingView: View {
    let model: AppModel

    var body: some View {
        let player = model.player
        let accent = model.palette.accentColor

        GeometryReader { geo in
            let artSize = min(geo.size.height * 0.5, geo.size.width * 0.36, 460)

            ZStack {
                // A more saturated take on the background, just for this view.
                BackgroundView(palette: model.palette,
                               theme: { var t = model.settings.theme; t.vividness = min(1, t.vividness + 0.25); return t }(),
                               isActive: player.isPlaying)

                HStack(spacing: 56) {
                    VStack(spacing: 26) {
                        BreathingArtwork(artwork: model.nowPlayingArtwork, size: artSize,
                                         glow: accent, isPlaying: player.isPlaying)

                        VStack(spacing: 6) {
                            if let source = model.playingFromName {
                                Text("PLAYING FROM \(source.uppercased())")
                                    .font(.caption.weight(.semibold))
                                    .tracking(0.8)
                                    .foregroundStyle(.secondary)
                            }
                            Text(player.trackID == nil ? "Not Playing" : player.name)
                                .font(.system(size: 26, weight: .bold))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            if let track = model.currentTrack {
                                ArtistLink(model: model, track: track, font: .system(size: 16))
                            } else {
                                Text(player.artist).font(.system(size: 16)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: artSize + 120)

                        ProgressBar(model: model, height: 4)
                            .frame(width: artSize + 60)

                        HStack(spacing: 30) {
                            Button { model.perform(.toggleShuffle) } label: { Image(systemName: "shuffle") }
                                .buttonStyle(IconButtonStyle(active: player.shuffle, activeColor: accent))
                            TransportControls(model: model, size: 52)
                            Button { model.perform(.cycleRepeat) } label: {
                                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                            }
                            .buttonStyle(IconButtonStyle(active: player.repeatMode != .off, activeColor: accent))
                        }
                        .font(.system(size: 16, weight: .semibold))

                        HStack(spacing: 10) {
                            Chip(model: model, title: player.favorited ? "Favourited" : "Favourite",
                                 symbol: player.favorited ? "heart.fill" : "heart", active: player.favorited) {
                                model.perform(.toggleFavourite)
                            }
                            if !model.settings.quickPlaylist1.isEmpty {
                                Chip(model: model, title: model.settings.quickPlaylist1, symbol: "plus") {
                                    model.perform(.addToQuickPlaylist1)
                                }
                            }
                            if !model.settings.quickPlaylist2.isEmpty {
                                Chip(model: model, title: model.settings.quickPlaylist2, symbol: "plus") {
                                    model.perform(.addToQuickPlaylist2)
                                }
                            }
                        }
                    }

                    if geo.size.width > 900 {
                        UpNextPanel(model: model)
                            .frame(width: 300)
                            .frame(maxHeight: artSize + 260)
                    }
                }
                .padding(40)

                VStack {
                    HStack {
                        Spacer()
                        Button { model.isNowPlayingPresented = false } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(RoundButtonStyle(size: 36))
                            .help("Close (Esc)")
                    }
                    Spacer()
                }
                .padding(.top, 36)
                .padding(.trailing, 22)
            }
        }
    }
}

/// Album art with a coloured glow that gently pulses while playing.
private struct BreathingArtwork: View {
    let artwork: Artwork?
    let size: CGFloat
    let glow: Color
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = isPlaying ? (sin(t * 1.2) + 1) / 2 : 0
            ArtworkImage(artwork: artwork, size: size, cornerRadius: size * 0.06, preferFull: true)
                .scaleEffect(isPlaying ? 1 : 0.96)
                .shadow(color: glow.opacity(0.18 + 0.12 * pulse), radius: 36, y: 12)
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: isPlaying)
    }
}

private struct Chip: View {
    let model: AppModel
    let title: String
    let symbol: String
    var active = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? model.palette.accentColor : .primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.white.opacity(hovering ? 0.13 : 0.08), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
    }
}

struct UpNextPanel: View {
    let model: AppModel
    var glass = true

    var body: some View {
        let upNext = model.upNext

        VStack(alignment: .leading, spacing: 10) {
            Text("Up Next").font(.system(size: 15, weight: .semibold))
            if upNext.isEmpty {
                Text(model.player.shuffle ? "Shuffling — Music picks the next song." : "Nothing queued.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(upNext) { track in
                            Button { Task { await model.playFromQueue(trackID: track.id) } } label: {
                                HStack(spacing: 10) {
                                    TrackArtwork(model: model, track: track, size: 34)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(track.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(glass ? 16 : 0)
        .background {
            if glass { Color.clear.glassPanel(cornerRadius: 16) }
        }
    }
}

/// What a very small window shows (a quarter of the screen or less): the
/// song, the controls and the queue. Nothing else.
struct CompactPlayerView: View {
    let model: AppModel

    var body: some View {
        let player = model.player
        let accent = model.palette.accentColor

        GeometryReader { geo in
            let side = geo.size.width > geo.size.height * 1.25
            let artSize = min(side ? geo.size.height * 0.42 : geo.size.height * 0.3, geo.size.width * 0.45, 200)

            let header = VStack(alignment: side ? .leading : .center, spacing: 10) {
                Button { model.perform(.toggleNowPlaying) } label: {
                    ArtworkImage(artwork: model.nowPlayingArtwork, size: artSize, cornerRadius: 8, preferFull: true)
                        .shadow(color: .black.opacity(0.3), radius: 10, y: 5)
                }
                .buttonStyle(.plain)
                VStack(alignment: side ? .leading : .center, spacing: 2) {
                    Text(player.trackID == nil ? "Not Playing" : player.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(player.trackID == nil ? "⌘K to search" : player.artist)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ProgressBar(model: model, height: 3, showTimes: false)
                    .frame(maxWidth: max(artSize, 160))
                HStack(spacing: 18) {
                    Button { model.perform(.toggleFavourite) } label: {
                        Image(systemName: player.favorited ? "heart.fill" : "heart")
                    }
                    .buttonStyle(IconButtonStyle(active: player.favorited, activeColor: accent))
                    TransportControls(model: model, size: 32)
                    Button { model.perform(.quickSearch) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(IconButtonStyle())
                }
                .font(.system(size: 13, weight: .semibold))
            }

            Group {
                if side {
                    HStack(alignment: .top, spacing: 18) {
                        header.frame(width: max(artSize, 180))
                        UpNextPanel(model: model, glass: false)
                    }
                } else {
                    VStack(spacing: 14) {
                        header
                        UpNextPanel(model: model, glass: false)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 34)
            .padding(.bottom, 12)
        }
    }
}
