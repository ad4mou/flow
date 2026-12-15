import SwiftUI

// MARK: - Artwork

/// A track's cover art (thumbnail), loading lazily from the artwork store.
struct TrackArtwork: View {
    let model: AppModel
    let track: Track
    var size: CGFloat = 40
    var cornerRadius: CGFloat? = nil

    var body: some View {
        ArtworkImage(artwork: model.artworks.artwork(for: track), size: size,
                     cornerRadius: cornerRadius ?? size * 0.14)
    }
}

/// Renders an `Artwork` (observed, so it fades in when loaded).
struct ArtworkImage: View {
    let artwork: Artwork?
    let size: CGFloat
    var cornerRadius: CGFloat = 8
    var preferFull = false

    var body: some View {
        let image = preferFull ? (artwork?.full ?? artwork?.thumbnail) : artwork?.thumbnail
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Rectangle().fill(.white.opacity(0.08))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.34, weight: .medium))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: image != nil)
    }
}

/// An artist's round photo (from Apple Music), or their first cover until it loads.
struct ArtistAvatar: View {
    let model: AppModel
    let name: String
    let size: CGFloat

    var body: some View {
        let photo = model.artistPhoto(name)
        Group {
            if let image = photo.image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .transition(.opacity)
            } else if let first = model.trackIDs(byArtist: name).lazy.compactMap({ model.tracksByID[$0] }).first {
                TrackArtwork(model: model, track: first, size: size, cornerRadius: size / 2)
            } else {
                Circle().fill(.white.opacity(0.08)).frame(width: size, height: size)
                    .overlay(Image(systemName: "person.fill").foregroundStyle(.tertiary))
            }
        }
        .animation(.easeOut(duration: 0.25), value: photo.image != nil)
    }
}

// MARK: - Playlist covers

/// A playlist's cover: its artwork image, a symbol/emoji on a gradient, or a
/// 2×2 mosaic of album art from its songs.
struct PlaylistCover: View {
    let model: AppModel
    let playlist: Playlist
    var size: CGFloat = 40

    var body: some View {
        let style = model.style(for: playlist)
        let radius = size * 0.14
        let _ = model.coverVersion
        Group {
            switch style.kind {
            case .image:
                if let image = CoverImages.image(for: playlist.id) {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                } else {
                    mosaic(style)
                }
            case .mosaic:
                mosaic(style)
            case .symbol:
                gradientTile(style) {
                    Image(systemName: style.symbol)
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(.white)
                }
            case .emoji:
                gradientTile(style) {
                    Text(style.emoji).font(.system(size: size * 0.48))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
    }

    private func gradientTile(_ style: PlaylistStyle, @ViewBuilder content: () -> some View) -> some View {
        ZStack {
            LinearGradient(colors: style.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            content()
        }
    }

    @ViewBuilder
    private func mosaic(_ style: PlaylistStyle) -> some View {
        let covers = coverTracks
        if covers.count >= 4 {
            let half = size / 2
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    TrackArtwork(model: model, track: covers[0], size: half, cornerRadius: 0)
                    TrackArtwork(model: model, track: covers[1], size: half, cornerRadius: 0)
                }
                HStack(spacing: 0) {
                    TrackArtwork(model: model, track: covers[2], size: half, cornerRadius: 0)
                    TrackArtwork(model: model, track: covers[3], size: half, cornerRadius: 0)
                }
            }
        } else if let first = covers.first {
            TrackArtwork(model: model, track: first, size: size, cornerRadius: 0)
        } else {
            gradientTile(style) {
                Image(systemName: playlist.isFolder ? "folder.fill" : "music.note.list")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }

    /// The first four songs with different album art.
    private var coverTracks: [Track] {
        var seen = Set<String>()
        var result: [Track] = []
        for id in playlist.trackIDs {
            guard let track = model.tracksByID[id], seen.insert(track.artworkKey).inserted else { continue }
            result.append(track)
            if result.count == 4 { break }
        }
        return result
    }
}

// MARK: - Equalizer

/// Little bouncing bars marking the song that's playing.
struct EqualizerBars: View {
    var isPlaying: Bool
    var color: Color
    var height: CGFloat = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: height * 0.16) {
                ForEach(0..<3) { i in
                    let phase = t * (4.5 + Double(i) * 1.3) + Double(i) * 1.3
                    let level = isPlaying ? 0.35 + 0.65 * abs(sin(phase)) : 0.35
                    Capsule()
                        .fill(color)
                        .frame(width: height * 0.18, height: height * level)
                }
            }
            .frame(height: height, alignment: .bottom)
            .animation(.linear(duration: 1 / 10), value: isPlaying)
        }
    }
}

// MARK: - Glass

extension View {
    /// A frosted panel; uses Liquid Glass where available.
    @ViewBuilder
    func glassPanel(cornerRadius: CGFloat, tint: Color? = nil) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(tint?.opacity(0.08)), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
        }
    }

    /// Capsule-shaped glass for fields and chips.
    @ViewBuilder
    func glassCapsule(tint: Color? = nil) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular.tint(tint), in: Capsule())
        } else {
            self.background(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: Capsule())
        }
    }

    /// The standard subtle hover highlight used across the app.
    func hoverHighlight(_ hovering: Bool, selected: Bool = false, accent: Color = .accentColor,
                        cornerRadius: CGFloat = 8) -> some View {
        background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(selected ? AnyShapeStyle(accent.opacity(0.2)) : AnyShapeStyle(.white.opacity(hovering ? 0.06 : 0)))
        }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - Buttons

/// A round button. Hover brightens it; only a press changes its size.
struct RoundButtonStyle: ButtonStyle {
    var size: CGFloat = 32
    var fill: Color? = nil
    var foreground: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, size: size, fill: fill, foreground: foreground)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let size: CGFloat
        let fill: Color?
        let foreground: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background {
                    Circle().fill(fill ?? Color.white.opacity(hovering ? 0.14 : 0.07))
                        .brightness(fill != nil && hovering ? 0.06 : 0)
                }
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .onHover { hovering = $0 }
                .contentShape(Circle())
        }
    }
}

/// Plain icon button that brightens on hover.
struct IconButtonStyle: ButtonStyle {
    var active = false
    var activeColor: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, active: active, activeColor: activeColor)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let active: Bool
        let activeColor: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(active ? AnyShapeStyle(activeColor) : AnyShapeStyle(hovering ? .primary : .secondary))
                .opacity(configuration.isPressed ? 0.6 : 1)
                .onHover { hovering = $0 }
                .contentShape(Rectangle())
        }
    }
}

/// Press feedback for card-like buttons: a slight dim, no movement.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// MARK: - Formatting

enum Format {
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–:––" }
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func longDuration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits))
    }
}
