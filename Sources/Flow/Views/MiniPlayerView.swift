import SwiftUI

/// The menu bar player: artwork, song, progress and the most-used actions.
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player

        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ArtworkView(image: model.artwork, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.trackID == nil ? "Not Playing" : player.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(player.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            ProgressBar()
            TransportControls(large: true)

            HStack {
                Button { Task { await model.toggleFavourite() } } label: {
                    Label("Favourite", systemImage: player.favorited ? "star.fill" : "star")
                }
                Spacer()
                Button { model.perform(.addToQuickPlaylist1) } label: {
                    Label(model.settings.quickPlaylist1, systemImage: "plus")
                }
                Button { model.perform(.addToQuickPlaylist2) } label: {
                    Label(model.settings.quickPlaylist2, systemImage: "plus")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack {
                Button { model.perform(.shuffleMainPlaylist) } label: {
                    Label("Shuffle \(model.settings.mainPlaylist)", systemImage: "shuffle")
                }
                Spacer()
                Button("Open Flow") { model.showWindow() }
            }
            .buttonStyle(.borderless)
            .font(.callout)

            if let toast = model.toast {
                Label(toast.message, systemImage: toast.symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 320)
        .task { await model.refreshPlayer() }
    }
}
