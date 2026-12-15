import SwiftUI

/// The songs of the selected library item, with a filter field and sortable columns.
struct TrackListView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var filterFocused: Bool
    @FocusState private var tableFocused: Bool

    var body: some View {
        @Bindable var model = model

        ScrollViewReader { proxy in
            Table(model.visibleTracks, selection: $model.trackSelection, sortOrder: $model.sortOrder) {
                TableColumn("") { track in
                    PlayingIndicator(isCurrent: track.id == model.player.trackID, isPlaying: model.player.isPlaying)
                }
                .width(18)

                TableColumn("Title", value: \.name) { track in
                    Text(track.name).fontWeight(track.id == model.player.trackID ? .semibold : .regular)
                }
                .width(min: 160, ideal: 300)

                TableColumn("Artist", value: \.artist)
                    .width(min: 100, ideal: 180)

                TableColumn("Album", value: \.album)
                    .width(min: 100, ideal: 200)

                TableColumn("Time", value: \.duration) { track in
                    Text(Format.duration(track.duration)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(48)

                TableColumn("Added", value: \.dateAddedSortKey) { track in
                    Text(track.dateAdded.map(Format.date) ?? "").foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90)

                TableColumn("★", value: \.favouriteSortKey) { track in
                    if track.favorited {
                        Image(systemName: "star.fill").foregroundStyle(.pink).font(.caption)
                    }
                }
                .width(22)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first {
                    Button("Play") { Task { await model.play(trackID: id) } }
                    Button("Show in Music") { model.reveal(trackID: id) }
                }
            } primaryAction: { ids in
                // Double-click (Return is handled by the "Play Selected Song" shortcut).
                if let id = ids.first { Task { await model.play(trackID: id) } }
            }
            .focused($tableFocused)
            .onChange(of: model.scrollTarget) { _, target in
                guard let target else { return }
                tableFocused = true
                withAnimation { proxy.scrollTo(target, anchor: .center) }
                model.scrollTarget = nil
            }
        }
        .navigationTitle(model.selectionTitle)
        .searchable(text: $model.filterText, placement: .toolbar, prompt: "Filter")
        .searchFocused($filterFocused)
        .onChange(of: model.isFilterFocused) { _, focused in
            if focused { filterFocused = true; model.isFilterFocused = false }
        }
        .onSubmit(of: .search) { tableFocused = true; selectFirstIfNeeded() }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.selectionTitle).font(.headline).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 4)
            }
            ToolbarItemGroup {
                Button { playAll(shuffled: false) } label: { Label("Play", systemImage: "play.fill") }
                    .help("Play from the top")
                Button { playAll(shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
                    .help("Shuffle this list")
                Button { model.perform(.quickSearch) } label: { Label("Quick Search", systemImage: "magnifyingglass") }
                    .help("Quick search the whole library")
            }
        }
        .overlay {
            if model.visibleTracks.isEmpty {
                if !model.filterText.isEmpty {
                    ContentUnavailableView.search(text: model.filterText)
                } else if model.tracks.isEmpty {
                    ContentUnavailableView {
                        Label(model.isRefreshing ? "Reading Library…" : "No Songs", systemImage: "music.note")
                    } description: {
                        Text(model.lastError ?? "Flow reads your library from the Music app.")
                    }
                }
            }
        }
    }

    private var subtitle: String {
        let tracks = model.visibleTracks
        let total = tracks.reduce(0) { $0 + $1.duration }
        return "\(tracks.count) songs · \(Format.longDuration(total))"
    }

    private func playAll(shuffled: Bool) {
        Task {
            if let playlist = model.selectedPlaylist, !playlist.isFolder {
                await model.play(playlist: playlist, shuffled: shuffled)
            } else if let first = shuffled ? model.visibleTracks.randomElement() : model.visibleTracks.first {
                // Library or folder: start playback in the library context.
                await model.playFromLibrary(trackID: first.id)
            }
        }
    }

    private func selectFirstIfNeeded() {
        if model.trackSelection.isEmpty, let first = model.visibleTracks.first {
            model.trackSelection = [first.id]
        }
    }
}

/// Table cells get plain values rather than reading the environment:
/// rows are hosted by AppKit and may be built outside the view's environment.
private struct PlayingIndicator: View {
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        if isCurrent {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .font(.caption)
                .foregroundStyle(.tint)
        }
    }
}

private extension Track {
    var dateAddedSortKey: Date { dateAdded ?? .distantPast }
    var favouriteSortKey: Int { favorited ? 1 : 0 }
}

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
