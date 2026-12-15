import SwiftUI

/// The bar at the bottom of the window: artwork, song info, progress and controls.
struct NowPlayingBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player

        HStack(spacing: 14) {
            ArtworkView(image: model.artwork, size: 48)
                .onTapGesture { model.jumpToCurrentTrack() }
                .help("Jump to current song")

            VStack(alignment: .leading, spacing: 2) {
                Text(player.trackID == nil ? "Not Playing" : player.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(player.trackID == nil ? " " : "\(player.artist) — \(player.album)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 140, maxWidth: 280, alignment: .leading)

            TransportControls()

            ProgressBar()
                .frame(minWidth: 140)

            HStack(spacing: 10) {
                Button { Task { await model.toggleFavourite() } } label: {
                    Image(systemName: player.favorited ? "star.fill" : "star")
                        .foregroundStyle(player.favorited ? AnyShapeStyle(.pink) : AnyShapeStyle(.secondary))
                }
                .help("Favourite")

                Button { model.perform(.toggleShuffle) } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(player.shuffle ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .help("Shuffle")

                Button { model.perform(.cycleRepeat) } label: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                        .foregroundStyle(player.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                }
                .help("Repeat")

                VolumeSlider()
                    .frame(width: 90)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct TransportControls: View {
    @Environment(AppModel.self) private var model
    var large = false

    var body: some View {
        HStack(spacing: large ? 22 : 16) {
            Button { model.perform(.previousTrack) } label: { Image(systemName: "backward.fill") }
            Button { model.perform(.playPause) } label: {
                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(large ? .title : .title2)
                    .frame(width: 28)
                    .contentTransition(.symbolEffect(.replace))
            }
            Button { model.perform(.nextTrack) } label: { Image(systemName: "forward.fill") }
        }
        .font(large ? .title3 : .body)
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
    }
}

/// Song progress. Interpolates locally between Music's updates, so it moves
/// smoothly without polling Music every second.
struct ProgressBar: View {
    @Environment(AppModel.self) private var model
    @State private var dragValue: Double?

    var body: some View {
        let player = model.player
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = dragValue ?? player.currentPosition(at: context.date)
            HStack(spacing: 8) {
                Text(Format.duration(position))
                    .frame(width: 40, alignment: .trailing)
                Slider(value: Binding(
                    get: { position },
                    set: { dragValue = $0 }
                ), in: 0...max(player.duration, 1)) { editing in
                    if !editing, let value = dragValue {
                        Task {
                            await model.seek(to: value)
                            dragValue = nil
                        }
                    }
                }
                .controlSize(.small)
                Text(Format.duration(player.duration))
                    .frame(width: 40, alignment: .leading)
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .disabled(player.trackID == nil)
    }
}

struct VolumeSlider: View {
    @Environment(AppModel.self) private var model
    @State private var dragValue: Double?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "speaker.fill").font(.caption2).foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { dragValue ?? Double(model.player.volume) },
                set: { dragValue = $0 }
            ), in: 0...100) { editing in
                if !editing, let value = dragValue {
                    Task {
                        await model.setVolume(Int(value))
                        dragValue = nil
                    }
                }
            }
            .controlSize(.mini)
        }
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
    }
}
