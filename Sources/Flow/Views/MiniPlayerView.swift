import SwiftUI

/// The menu bar player: tinted with the song's colours, with the most-used actions.
struct MiniPlayerView: View {
    let model: AppModel

    var body: some View {
        let player = model.player
        let accent = model.palette.accentColor

        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ArtworkImage(artwork: model.nowPlayingArtwork, size: 76, cornerRadius: 12, preferFull: true)
                    .shadow(color: accent.opacity(0.5), radius: 12, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.trackID == nil ? "Not Playing" : player.name)
                        .font(.headline)
                        .lineLimit(2)
                    Text(player.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            ProgressBar(model: model, height: 4)
            TransportControls(model: model, size: 44)

            HStack(spacing: 8) {
                pill(player.favorited ? "Favourited" : "Favourite", player.favorited ? "heart.fill" : "heart",
                     active: player.favorited) { model.perform(.toggleFavourite) }
                if !model.settings.quickPlaylist1.isEmpty {
                    pill(model.settings.quickPlaylist1, "plus") { model.perform(.addToQuickPlaylist1) }
                }
                if !model.settings.quickPlaylist2.isEmpty {
                    pill(model.settings.quickPlaylist2, "plus") { model.perform(.addToQuickPlaylist2) }
                }
            }

            HStack {
                Button { model.perform(.shuffleMainPlaylist) } label: {
                    Label("Shuffle \(model.settings.mainPlaylistTitle)", systemImage: "shuffle")
                }
                Spacer()
                Button("Open Flow") { model.showWindow() }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(IconButtonStyle())
            .font(.callout.weight(.medium))

            if let toast = model.toast {
                Label(toast.message, systemImage: toast.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
            }
        }
        .padding(16)
        .frame(width: 330)
        .background {
            LinearGradient(colors: model.palette.colors.prefix(2).map { $0.color.opacity(0.35) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .tint(accent)
        .fontDesign(model.settings.theme.fontDesign)
        .task { await model.refreshPlayer() }
    }

    private func pill(_ title: String, _ symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(active ? model.palette.accentColor : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }
}
