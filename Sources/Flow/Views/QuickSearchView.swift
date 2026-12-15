import SwiftUI

/// Spotlight-style palette over the whole library: type, arrow to a result,
/// Return to play it (or open a playlist). Esc closes.
struct QuickSearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var fieldFocused: Bool

    private enum Result: Identifiable {
        case playlist(Playlist)
        case track(Track)

        var id: String {
            switch self {
            case .playlist(let p): "p-\(p.id)"
            case .track(let t): "t-\(t.id)"
            }
        }
    }

    private var results: [Result] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let playlists = model.searchPlaylists(q).prefix(4).map(Result.playlist)
        let tracks = model.searchLibrary(q, limit: 40).map(Result.track)
        return Array(playlists) + tracks
    }

    var body: some View {
        let results = results

        ZStack(alignment: .top) {
            Color.black.opacity(0.12)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search songs, artists, albums, playlists", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($fieldFocused)
                        .onSubmit { activate(results) }
                        .onKeyPress(.downArrow) { move(1, count: results.count); return .handled }
                        .onKeyPress(.upArrow) { move(-1, count: results.count); return .handled }
                        .onKeyPress(.escape) { close(); return .handled }
                }
                .padding(14)

                if !results.isEmpty {
                    Divider()
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                    row(result, highlighted: index == highlighted)
                                        .id(index)
                                        .onTapGesture { highlighted = index; activate(results) }
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 380)
                        .onChange(of: highlighted) { _, index in proxy.scrollTo(index) }
                    }
                }
            }
            .frame(width: 560)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
            .padding(.top, 70)
        }
        .onAppear { fieldFocused = true }
        .onChange(of: query) { highlighted = 0 }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    @ViewBuilder
    private func row(_ result: Result, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            switch result {
            case .playlist(let playlist):
                Image(systemName: playlist.symbol).frame(width: 20)
                Text(playlist.name).lineLimit(1)
                Spacer()
                Text(playlist.isFolder ? "Folder" : "Playlist").font(.caption).foregroundStyle(.secondary)
            case .track(let track):
                Image(systemName: track.favorited ? "star.fill" : "music.note")
                    .foregroundStyle(track.favorited ? AnyShapeStyle(.pink) : AnyShapeStyle(.secondary))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.name).lineLimit(1)
                    Text("\(track.artist) — \(track.album)")
                        .font(.caption)
                        .foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }
                Spacer()
                Text(Format.duration(track.duration)).font(.caption).monospacedDigit()
                    .foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(highlighted ? .white : .primary)
        .background(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        highlighted = (highlighted + delta + count) % count
    }

    private func activate(_ results: [Result]) {
        guard results.indices.contains(highlighted) else { return }
        switch results[highlighted] {
        case .playlist(let playlist):
            model.sidebarSelection = .playlist(playlist.id)
        case .track(let track):
            Task { await model.playFromLibrary(trackID: track.id) }
        }
        close()
    }

    private func close() {
        model.isQuickSearchPresented = false
    }
}
