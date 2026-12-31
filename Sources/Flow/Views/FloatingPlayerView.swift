import SwiftUI

/// The mini player (⌃A from anywhere). A quick pop-up: it has the keyboard
/// while it's open (⌘→, Space, ⌘L… all work) and hides when you're done
/// (see `FloatingPlayerController`). Drag it anywhere; it remembers where.
/// Click the cover to open Flow.
struct FloatingPlayerView: View {
    let model: AppModel
    let dragger: PanelDragger
    @State private var hovering = false

    var body: some View {
        let player = model.player
        let accent = model.palette.accentColor

        HStack(spacing: 12) {
            Button { model.showWindow() } label: {
                ArtworkImage(artwork: model.nowPlayingArtwork, size: 64, cornerRadius: 8, preferFull: true)
            }
            .buttonStyle(.plain)
            .help("Open Flow")

            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.trackID == nil ? "Not Playing" : player.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(player.trackID == nil ? "Type to search" : player.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .allowsHitTesting(false) // dragging the title moves the player

                HStack(spacing: 16) {
                    Button { model.perform(.previousTrack) } label: { Image(systemName: "backward.fill") }
                    Button { model.perform(.playPause) } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15))
                            .frame(width: 16)
                    }
                    Button { model.perform(.nextTrack) } label: { Image(systemName: "forward.fill") }
                    Spacer(minLength: 0)
                    Button { model.perform(.toggleFavourite) } label: {
                        Image(systemName: player.favorited ? "heart.fill" : "heart")
                    }
                    .foregroundStyle(player.favorited ? accent : .secondary)
                    Button { model.perform(.quickSearch) } label: { Image(systemName: "magnifyingglass") }
                        .help("Search (or just start typing)")
                    Button { model.perform(.showQueue) } label: { Image(systemName: "list.bullet") }
                        .help("Queue")
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(IconButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            ProgressBar(model: model, height: 2, showTimes: false)
                .frame(height: 6)
                .padding(.horizontal, 14)
                .padding(.bottom, 2)
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { model.perform(.toggleFloatingPlayer) } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(RoundButtonStyle(size: 16))
                .padding(6)
                .help("Hide (Esc)")
            }
        }
        .background { PanelDragArea(dragger: dragger) }
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [accent.opacity(0.28), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .glassPanel(cornerRadius: 16, tint: accent)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering = $0 }
        .preferredColorScheme(model.settings.theme.colorScheme)
        .fontDesign(model.settings.theme.fontDesign)
        .tint(accent)
    }
}
