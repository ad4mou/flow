import SwiftUI

/// Playlists and folders, mirroring Music.app's own structure.
struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        List(selection: $model.sidebarSelection) {
            Section("Library") {
                row(title: "Songs", symbol: "music.note", count: model.tracks.count)
                    .tag(SidebarItem.library)
            }
            Section("Playlists") {
                ForEach(model.sidebarRoots) { playlist in
                    PlaylistRow(model: model, playlist: playlist)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if model.isRefreshing {
                ProgressView().controlSize(.small).padding(10)
            }
        }
    }

    private func row(title: String, symbol: String, count: Int) -> some View {
        Label {
            HStack {
                Text(title).lineLimit(1)
                Spacer()
                Text("\(count)").font(.caption).foregroundStyle(.tertiary).monospacedDigit()
            }
        } icon: {
            Image(systemName: symbol)
        }
    }
}

/// A playlist row; folders expand to show their children.
/// Takes the model directly: list rows are hosted by AppKit cells, which can
/// be built outside the SwiftUI environment.
private struct PlaylistRow: View {
    let model: AppModel
    let playlist: Playlist
    @State private var expanded = true

    var body: some View {
        if playlist.isFolder {
            DisclosureGroup(isExpanded: $expanded) {
                ForEach(model.sidebarChildren[playlist.id] ?? []) { child in
                    PlaylistRow(model: model, playlist: child)
                }
            } label: {
                label.tag(SidebarItem.playlist(playlist.id))
            }
        } else {
            label
                .tag(SidebarItem.playlist(playlist.id))
                .contextMenu {
                    Button("Play") { Task { await model.play(playlist: playlist, shuffled: false) } }
                    Button("Shuffle") { Task { await model.play(playlist: playlist, shuffled: true) } }
                }
        }
    }

    private var label: some View {
        Label {
            HStack {
                Text(playlist.name).lineLimit(1)
                Spacer()
                if model.player.playlistID == playlist.id && model.player.isPlaying {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption2)
                        .foregroundStyle(.tint)
                } else if !playlist.isFolder {
                    Text("\(playlist.trackIDs.count)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
        } icon: {
            Image(systemName: playlist.symbol)
        }
    }
}
