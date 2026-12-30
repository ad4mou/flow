import AppKit
import SwiftUI

/// A playlist, all songs or an artist: a header tinted with its colour, then
/// the songs. Columns drop away as the window narrows.
struct TrackListView: View {
    let model: AppModel
    @FocusState private var filterFocused: Bool
    @State private var width: CGFloat = 1000

    private var narrow: Bool { width < 640 }

    var body: some View {
        let tracks = model.visibleTracks

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    header
                    Section {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(model: model, track: track, index: index + 1, width: width)
                                .id(track.id)
                        }
                    } header: {
                        toolbar
                    }
                    if tracks.isEmpty { emptyState }
                }
                .padding(.bottom, 90)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .scrollIndicators(.automatic)
            .onChange(of: model.scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.snappy) { proxy.scrollTo(target, anchor: .center) }
                model.scrollTarget = nil
            }
            .onAppear {
                if let target = model.scrollTarget {
                    proxy.scrollTo(target, anchor: .center)
                    model.scrollTarget = nil
                }
            }
        }
        .onChange(of: model.isFilterFocused, initial: true) { _, focused in
            if focused { filterFocused = true; model.isFilterFocused = false }
        }
    }

    // MARK: Header

    private var header: some View {
        let playlist = model.selectedPlaylist
        let tint = headerTint

        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.12), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: headerHeight)

            HStack(alignment: .bottom, spacing: 20) {
                Group {
                    if let playlist {
                        PlaylistCover(model: model, playlist: playlist, size: coverSize)
                    } else if case .artist = model.route {
                        ArtistAvatar(model: model, name: model.routeTitle, size: coverSize)
                    } else if let cover = CoverImages.image(for: "library") {
                        // The whole library's cover (Customise: replace covers/library.jpg).
                        Image(nsImage: cover)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: coverSize, height: coverSize)
                            .clipShape(RoundedRectangle(cornerRadius: coverSize * 0.14, style: .continuous))
                    } else {
                        ZStack {
                            LinearGradient(colors: [model.palette.accentColor, model.palette.colors.last?.color ?? .purple],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "music.note")
                                .font(.system(size: coverSize * 0.38, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: coverSize, height: coverSize)
                        .clipShape(RoundedRectangle(cornerRadius: coverSize * 0.14, style: .continuous))
                    }
                }
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)

                VStack(alignment: .leading, spacing: 4) {
                    Text(kindLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    Text(model.routeTitle)
                        .font(.system(size: narrow ? 24 : 32, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Text(stats)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(height: headerHeight)
    }

    private var coverSize: CGFloat { narrow ? 96 : 148 }
    private var headerHeight: CGFloat { coverSize + 72 }

    /// The header colour: the playlist's own colour (cover gradient or first album).
    private var headerTint: Color {
        if case .artist = model.route, let first = model.visibleTracks.first {
            let colors = model.artworks.artwork(for: first).colors
            if let vivid = colors.max(by: { $0.hsb.s * $0.hsb.b < $1.hsb.s * $1.hsb.b }) {
                return vivid.adjusted(saturation: 0.3...1, brightness: 0.35...0.9).color
            }
        }
        guard let playlist = model.selectedPlaylist else { return model.palette.accentColor }
        let style = model.style(for: playlist)
        if style.kind != .mosaic { return style.primaryColor.color }
        if let first = playlist.trackIDs.lazy.compactMap({ model.tracksByID[$0] }).first {
            let colors = model.artworks.artwork(for: first).colors
            if let vivid = colors.max(by: { $0.hsb.s * $0.hsb.b < $1.hsb.s * $1.hsb.b }) {
                return vivid.adjusted(saturation: 0.3...1, brightness: 0.35...0.9).color
            }
        }
        return model.palette.accentColor
    }

    private var kindLabel: String {
        if case .artist = model.route { return "ARTIST" }
        guard let playlist = model.selectedPlaylist else { return "LIBRARY" }
        switch playlist.kind {
        case .folder: return "FOLDER"
        case .smart: return "SMART PLAYLIST"
        default: return "PLAYLIST"
        }
    }

    private var stats: String {
        let tracks = model.visibleTracks
        let total = tracks.reduce(0) { $0 + $1.duration }
        let albums = Set(tracks.map(\.album)).count
        let artists = Set(tracks.map(\.artist)).count
        if case .artist = model.route {
            return "\(tracks.count) songs · \(albums) albums · \(Format.longDuration(total))"
        }
        return "\(tracks.count) songs · \(artists) artists · \(Format.longDuration(total))"
    }

    // MARK: Toolbar (pinned while scrolling)

    private var toolbar: some View {
        HStack(spacing: 10) {
            // Playing a list shuffles by default; the small button plays in order.
            PlayBubble(model: model, size: 36, symbol: "shuffle") { playAll(shuffled: true) }
                .help("Shuffle")
            Button { playAll(shuffled: false) } label: { Image(systemName: "list.number") }
                .buttonStyle(RoundButtonStyle(size: 30))
                .help("Play in Order")

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease")
                    .foregroundStyle(.secondary)
                TextField("Filter", text: Binding(get: { model.filterText }, set: { model.filterText = $0 }))
                    .textFieldStyle(.plain)
                    .focused($filterFocused)
                    .onSubmit {
                        // Return: select the first match and hand the keyboard
                        // to the list (Return again plays it).
                        selectFirst()
                        filterFocused = false
                    }
                    .onKeyPress(.escape) { model.filterText = ""; filterFocused = false; return .handled }
                    .onKeyPress(.downArrow) { filterFocused = false; selectFirst(); return .handled }
                    .frame(width: narrow ? 100 : 160)
                if !model.filterText.isEmpty {
                    Button { model.filterText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(IconButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .font(.system(size: 12.5))
            .glassCapsule()

            Menu {
                Picker("Sort", selection: Binding(get: { model.sort }, set: { model.sort = $0 })) {
                    ForEach(TrackSort.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.button)
            .buttonStyle(RoundButtonStyle(size: 30))
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sort")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background {
            // Solid-ish backdrop once pinned, so rows don't show through.
            Rectangle().fill(.ultraThinMaterial).mask(
                LinearGradient(colors: [.black, .black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
            )
            .padding(.bottom, -14)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: model.filterText.isEmpty ? "music.note" : "magnifyingglass")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.tertiary)
            Text(model.filterText.isEmpty ? (model.isRefreshing ? "Reading your library…" : "No songs here yet")
                                          : "No songs match “\(model.filterText)”")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func playAll(shuffled: Bool) {
        Task {
            if case .artist(let name) = model.route, model.filterText.isEmpty, model.sort == .playlistOrder {
                await model.playArtist(name, shuffled: shuffled)
            } else if let playlist = model.selectedPlaylist, model.filterText.isEmpty, model.sort == .playlistOrder {
                await model.play(playlist: playlist, shuffled: shuffled)
            } else {
                // Filtered or sorted lists (or all songs): queue exactly what's shown.
                let ids = model.visibleTracks.map(\.id)
                guard let first = shuffled ? ids.randomElement() : ids.first else { return }
                if shuffled != model.player.shuffle { await model.setShuffle(shuffled, announce: false) }
                await model.play(trackID: first)
            }
        }
    }

    private func selectFirst() {
        if model.selectedTrackID == nil { model.selectedTrackID = model.visibleTracks.first?.id }
    }
}

/// One song: number/equalizer, cover, title & artist, album, date, heart, time.
struct TrackRow: View {
    let model: AppModel
    let track: Track
    let index: Int
    var width: CGFloat = 1000
    @State private var hovering = false

    var body: some View {
        let theme = model.settings.theme
        let showAlbum = width > 640
        let showDate = width > 860
        let isCurrent = model.player.trackID == track.id
        let selected = model.selectedTrackID == track.id
        let accent = model.palette.accentColor
        let artSize = theme.rowHeight - 12

        HStack(spacing: 12) {
            ZStack {
                if isCurrent {
                    EqualizerBars(isPlaying: model.player.isPlaying, color: accent, height: 11)
                } else if hovering {
                    Image(systemName: "play.fill").font(.system(size: 11))
                } else {
                    Text("\(index)").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .frame(width: 26)

            if theme.showArtworkInList {
                TrackArtwork(model: model, track: track, size: artSize)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(accent) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if theme.density != .compact {
                    ArtistLink(model: model, track: track)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if theme.density == .compact {
                ArtistLink(model: model, track: track)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if showAlbum {
                Text(track.album)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if showDate {
                Text(track.dateAdded.map(Format.date) ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(width: 80, alignment: .leading)
            }

            Button { Task { await model.toggleFavourite(trackID: track.id) } } label: {
                Image(systemName: track.favorited ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(IconButtonStyle(active: track.favorited, activeColor: accent))
            .opacity(track.favorited || hovering ? 1 : 0)
            .help(track.favorited ? "Remove from Favourites" : "Add to Favourites")

            Text(Format.duration(track.duration))
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: theme.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selected ? AnyShapeStyle(accent.opacity(0.2))
                      : hovering ? AnyShapeStyle(.white.opacity(0.05))
                      : isCurrent ? AnyShapeStyle(accent.opacity(0.08)) : AnyShapeStyle(.clear))
        }
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { Task { await model.play(trackID: track.id) } }
        .simultaneousGesture(TapGesture().onEnded {
            model.selectedTrackID = track.id
            // Take the keyboard back from the Filter field, so Space, arrows
            // and Return act on the list again.
            if NSApp.keyWindow?.firstResponder is NSTextView { NSApp.keyWindow?.makeFirstResponder(nil) }
        })
        .contextMenu { TrackMenu(model: model, track: track) }
    }
}

/// The artist name; click to see all their songs.
struct ArtistLink: View {
    let model: AppModel
    let track: Track
    var font: Font = .system(size: 12)
    @State private var hovering = false

    var body: some View {
        Text(track.artist)
            .font(font)
            .foregroundStyle(hovering ? .primary : .secondary)
            .underline(hovering)
            .lineLimit(1)
            .onHover { hovering = $0 }
            .onTapGesture {
                model.isNowPlayingPresented = false
                model.route = .artist(model.primaryArtist(of: track))
            }
            .help("Show all songs by \(model.primaryArtist(of: track))")
    }
}

/// Right-click actions for a song.
struct TrackMenu: View {
    let model: AppModel
    let track: Track

    var body: some View {
        Button("Play", systemImage: "play.fill") { Task { await model.play(trackID: track.id) } }
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.playNext(trackID: track.id) }
        Button("Go to \(model.primaryArtist(of: track))", systemImage: "person.fill") {
            model.route = .artist(model.primaryArtist(of: track))
        }
        Divider()
        Button(track.favorited ? "Remove from Favourites" : "Add to Favourites",
               systemImage: track.favorited ? "heart.slash" : "heart") {
            Task { await model.toggleFavourite(trackID: track.id) }
        }
        Menu("Add to Playlist") {
            ForEach(model.editablePlaylists) { playlist in
                Button(playlist.name) { Task { await model.add(trackID: track.id, toPlaylistNamed: playlist.name) } }
            }
        }
        Divider()
        Button("Show in Music", systemImage: "arrow.up.forward.app") { model.reveal(trackID: track.id) }
    }
}
