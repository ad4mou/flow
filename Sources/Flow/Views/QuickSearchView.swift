import AppKit
import SwiftUI

/// The search panel (⌘K in Flow, ⌥K from any app). Two modes, switched with Tab:
///
/// - **Search:** Top Result, Artists, Songs, Playlists. With nothing typed it
///   shows what's playing, what's up next and recently added songs.
/// - **Queue:** everything coming up; typing filters it.
///
/// Keys: ↑↓ move · ↩ play (playlists shuffle) · ⇧↩ shuffle/play next/open · → open page ·
/// Tab queue · Esc close. With the field empty: Space play/pause, ← → previous/next.
/// Every in-app shortcut (⌘→, ⌘L, ⇧⌘G…) works here too.
struct QuickSearchView: View {
    let model: AppModel
    @State private var query = ""
    @State private var highlighted = 0
    @State private var results = Results()

    // MARK: Results

    enum Item: Identifiable, Equatable {
        case artist(SearchIndex.ArtistHit)
        case track(Track)
        case playlist(Playlist)

        var id: String {
            switch self {
            case .artist(let a): "a-\(a.name)"
            case .track(let t): "t-\(t.id)"
            case .playlist(let p): "p-\(p.id)"
            }
        }
    }

    struct Section: Equatable {
        var title: String
        var items: [Item]
        var large = false
    }

    struct Results: Equatable {
        var sections: [Section] = []
        var flat: [Item] { sections.flatMap(\.items) }
    }

    private func computeResults() -> Results {
        let q = query.trimmingCharacters(in: .whitespaces)
        if model.searchMode == .queue { return queueResults(filter: q) }
        guard !q.isEmpty else { return idleResults() }

        let artists = model.searchArtists(q, limit: 4)
        let songs = model.searchLibrary(q, limit: 40)
        let playlists = Array(model.searchPlaylists(q).prefix(4))

        var results = Results()
        // Typing a playlist's name ("work") makes it the top result: ↩ shuffles it.
        if let best = playlists.first, model.isStrongPlaylistMatch(q, best) {
            results.sections.append(Section(title: "Top Result", items: [.playlist(best)], large: true))
            results.sections.append(Section(title: "Playlists", items: playlists.dropFirst().map(Item.playlist)))
            results.sections.append(Section(title: "Artists", items: artists.map(Item.artist)))
            results.sections.append(Section(title: "Songs", items: songs.map(Item.track)))
        // The artist is the top result when their name starts with what you typed.
        } else if let best = artists.first, best.score >= 100 {
            results.sections.append(Section(title: "Top Result", items: [.artist(best)], large: true))
            results.sections.append(Section(title: "Playlists", items: playlists.map(Item.playlist)))
            results.sections.append(Section(title: "Artists", items: artists.dropFirst().map(Item.artist)))
            results.sections.append(Section(title: "Songs", items: songs.map(Item.track)))
        } else {
            if let first = songs.first { results.sections.append(Section(title: "Top Result", items: [.track(first)], large: true)) }
            // Playlists before the (long) song list so they're never buried.
            results.sections.append(Section(title: "Playlists", items: playlists.map(Item.playlist)))
            results.sections.append(Section(title: "Artists", items: artists.map(Item.artist)))
            results.sections.append(Section(title: "Songs", items: songs.dropFirst().map(Item.track)))
        }
        results.sections.removeAll { $0.items.isEmpty }
        return results
    }

    /// Nothing typed: up next, then recently added songs.
    private func idleResults() -> Results {
        var results = Results()
        let upNext = model.upNext.prefix(5).map(Item.track)
        if !upNext.isEmpty { results.sections.append(Section(title: "Up Next", items: Array(upNext))) }
        let recent = model.recentlyAddedTracks.prefix(8).map(Item.track)
        results.sections.append(Section(title: "Recently Added", items: Array(recent)))
        return results
    }

    private func queueResults(filter: String) -> Results {
        var tracks = model.upNext
        if !filter.isEmpty {
            let allowed = Set(model.searchLibrary(filter, limit: 500).map(\.id))
            tracks = tracks.filter { allowed.contains($0.id) }
        }
        let title = model.playingFromName.map { "Up Next · from \($0)" } ?? "Up Next"
        return Results(sections: [Section(title: title, items: tracks.map(Item.track))])
    }

    // MARK: View

    var body: some View {
        let accent = model.palette.accentColor
        let flat = results.flat

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: model.searchMode == .queue ? "list.bullet" : "magnifyingglass")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                SearchTextField(text: $query,
                                placeholder: model.searchMode == .queue ? "Filter the queue…" : "Search songs, artists, playlists…") { command in
                    handle(command, flat: flat)
                }
                .frame(height: 28)
                modeSwitch
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            NowPlayingStrip(model: model)

            if !flat.isEmpty {
                Divider().opacity(0.3)
                resultsList(accent: accent)
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty || model.searchMode == .queue {
                Text(model.searchMode == .queue ? "Nothing queued — play a playlist or a song." : "Nothing matches “\(query)”")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            }
            footer
        }
        .frame(maxWidth: 640)
        .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .glassPanel(cornerRadius: 18, tint: model.palette.accentColor)
        .padding(20)
        .onAppear {
            query = model.quickSearchSeed
            results = computeResults()
        }
        .onChange(of: query) { refresh() }
        .onChange(of: model.searchMode) { refresh() }
        .onChange(of: model.queue) { results = computeResults() }
    }

    private func refresh() {
        results = computeResults()
        highlighted = 0
    }

    private var modeSwitch: some View {
        HStack(spacing: 2) {
            modeButton("Search", .search)
            modeButton("Queue", .queue)
        }
        .padding(2)
        .background(.white.opacity(0.07), in: Capsule())
        .help("Tab switches")
    }

    private func modeButton(_ title: String, _ mode: SearchMode) -> some View {
        Button { model.searchMode = mode } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(model.searchMode == mode ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(.clear),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(model.searchMode == mode ? .primary : .secondary)
    }

    private func resultsList(accent: Color) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    let offsets = sectionOffsets
                    ForEach(Array(results.sections.enumerated()), id: \.offset) { s, section in
                        sectionHeader(section.title)
                        ForEach(Array(section.items.enumerated()), id: \.element.id) { i, item in
                            let index = offsets[s] + i
                            ResultRow(model: model, item: item, large: section.large,
                                      highlighted: highlighted == index, accent: accent)
                                .id(index)
                                .onTapGesture { highlighted = index; activate(item, shift: false) }
                        }
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 400)
            .scrollIndicators(.never)
            .onChange(of: highlighted) { _, index in proxy.scrollTo(index) }
        }
    }

    private var sectionOffsets: [Int] {
        var offsets: [Int] = []
        var total = 0
        for section in results.sections {
            offsets.append(total)
            total += section.items.count
        }
        return offsets
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 3)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            hint("↩", "Play")
            hint("⇧↩", "Shuffle / Next")
            hint("→", "Open")
            hint("⇥", "Queue")
            Spacer()
            hint("␣", "Pause")
            hint("← →", "Skip")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(.black.opacity(0.1))
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 3))
            Text(label).font(.caption2)
        }
        .foregroundStyle(.secondary)
    }

    // MARK: Keyboard

    private func handle(_ command: SearchTextField.Command, flat: [Item]) -> Bool {
        let empty = query.isEmpty
        switch command {
        case .up:
            if !flat.isEmpty { highlighted = (highlighted - 1 + flat.count) % flat.count }
        case .down:
            if !flat.isEmpty { highlighted = (highlighted + 1) % flat.count }
        case .submit(let shift):
            if flat.indices.contains(highlighted) { activate(flat[highlighted], shift: shift) }
        case .right:
            if empty { model.perform(.nextTrack); return true }
            guard flat.indices.contains(highlighted) else { return false }
            switch flat[highlighted] {
            case .track(let track): openArtist(model.primaryArtist(of: track))
            case .artist(let artist): openArtist(artist.name)
            case .playlist(let playlist): openPlaylist(playlist)
            }
        case .left:
            guard empty else { return false }
            model.perform(.previousTrack)
        case .space:
            model.perform(.playPause)
        case .tab:
            model.searchMode = model.searchMode == .search ? .queue : .search
        case .cancel:
            close()
        }
        return true
    }

    private func activate(_ item: Item, shift: Bool) {
        switch item {
        case .artist(let artist):
            if shift { Task { await model.playArtist(artist.name, shuffled: true) } }
            else { openArtist(artist.name); return }
        case .track(let track):
            if shift { model.playNext(trackID: track.id); return }
            if model.searchMode == .queue || model.upNext.contains(where: { $0.id == track.id }) {
                Task { await model.playFromQueue(trackID: track.id) }
            } else {
                Task { await model.playFromLibrary(trackID: track.id) }
            }
        case .playlist(let playlist):
            // ↩ shuffles the playlist; ⇧↩ (or →) opens its page.
            if shift || playlist.trackIDs.isEmpty { openPlaylist(playlist); return }
            Task { await model.play(playlist: playlist, shuffled: true) }
        }
        close()
    }

    private func openPlaylist(_ playlist: Playlist) {
        model.showWindow()
        model.isNowPlayingPresented = false
        model.route = .playlist(playlist.id)
        close()
    }

    private func openArtist(_ name: String) {
        model.showWindow()
        model.isNowPlayingPresented = false
        model.route = .artist(name)
        close()
    }

    private func close() {
        model.isQuickSearchPresented = false
    }
}

// MARK: - Rows

/// The song that's playing, with controls, at the top of the panel.
private struct NowPlayingStrip: View {
    let model: AppModel

    var body: some View {
        if let track = model.currentTrack {
            HStack(spacing: 10) {
                ArtworkImage(artwork: model.nowPlayingArtwork, size: 34, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                HStack(spacing: 14) {
                    Button { model.perform(.previousTrack) } label: { Image(systemName: "backward.fill") }
                    Button { model.perform(.playPause) } label: {
                        Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    Button { model.perform(.nextTrack) } label: { Image(systemName: "forward.fill") }
                    Button { model.perform(.toggleFavourite) } label: {
                        Image(systemName: model.player.favorited ? "heart.fill" : "heart")
                    }
                    .foregroundStyle(model.player.favorited ? model.palette.accentColor : .secondary)
                }
                .buttonStyle(IconButtonStyle())
                .font(.system(size: 12))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 10)
        }
    }
}

private struct ResultRow: View {
    let model: AppModel
    let item: QuickSearchView.Item
    let large: Bool
    let highlighted: Bool
    let accent: Color

    var body: some View {
        let size: CGFloat = large ? 52 : 34
        HStack(spacing: 12) {
            switch item {
            case .artist(let artist):
                ArtistAvatar(model: model, name: artist.name, size: size)
                VStack(alignment: .leading, spacing: 1) {
                    Text(artist.name).font(.system(size: large ? 17 : 13, weight: .semibold)).lineLimit(1)
                    Text("Artist · \(artist.trackIDs.count) songs").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            case .track(let track):
                TrackArtwork(model: model, track: track, size: size)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.name).font(.system(size: large ? 17 : 13, weight: .semibold)).lineLimit(1)
                    Text(([large ? "Song" : nil, track.artist, large ? nil : track.album] as [String?])
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if model.player.trackID == track.id {
                    EqualizerBars(isPlaying: model.player.isPlaying, color: accent, height: 10)
                }
                if track.favorited { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(accent) }
                Text(Format.duration(track.duration)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            case .playlist(let playlist):
                PlaylistCover(model: model, playlist: playlist, size: size)
                VStack(alignment: .leading, spacing: 1) {
                    Text(playlist.name).font(.system(size: large ? 17 : 13, weight: .semibold)).lineLimit(1)
                    Text(playlist.isFolder ? "Folder" : "Playlist · \(playlist.trackIDs.count) songs")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, large ? 8 : 5)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(highlighted ? AnyShapeStyle(accent.opacity(0.22)) : AnyShapeStyle(.clear))
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Search field

/// An AppKit text field for the panel. SwiftUI's `@FocusState` doesn't
/// reliably focus a field in a view that just appeared, so typing went
/// nowhere. This one makes itself first responder as soon as it's in a
/// window and reports navigation keys to the panel.
struct SearchTextField: NSViewRepresentable {
    enum Command { case up, down, left, right, space, tab, submit(shift: Bool), cancel }

    @Binding var text: String
    var placeholder: String
    /// Return true if the command was handled.
    var onCommand: (Command) -> Bool

    func makeNSView(context: Context) -> FocusingTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 18, weight: .regular)
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        return field
    }

    func updateNSView(_ field: FocusingTextField, context: Context) {
        context.coordinator.parent = self
        field.placeholderString = placeholder
        if field.stringValue != text {
            field.stringValue = text
            field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchTextField

        init(parent: SearchTextField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            // A space typed into an empty field means play/pause, not a search.
            if field.stringValue == " " {
                field.stringValue = ""
                _ = parent.onCommand(.space)
                return
            }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let atEnd = textView.selectedRange().location >= (textView.string as NSString).length
            switch selector {
            case #selector(NSResponder.moveUp(_:)): return parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): return parent.onCommand(.down)
            case #selector(NSResponder.insertTab(_:)): return parent.onCommand(.tab)
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)):
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                return parent.onCommand(.submit(shift: shift))
            case #selector(NSResponder.cancelOperation(_:)): return parent.onCommand(.cancel)
            case #selector(NSResponder.moveRight(_:)): return atEnd && parent.onCommand(.right)
            case #selector(NSResponder.moveLeft(_:)): return textView.string.isEmpty && parent.onCommand(.left)
            default: return false
            }
        }
    }
}

final class FocusingTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
            self.currentEditor()?.selectedRange = NSRange(location: (self.stringValue as NSString).length, length: 0)
        }
    }
}
