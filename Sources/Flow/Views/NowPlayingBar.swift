import SwiftUI

/// The player bar at the bottom of the window. Below ~760 pt wide it drops
/// the extras (shuffle, repeat, volume) and keeps song + controls.
struct NowPlayingBar: View {
    let model: AppModel
    var width: CGFloat = 1000

    var body: some View {
        let player = model.player
        let accent = model.palette.accentColor
        let roomy = width > 760

        HStack(spacing: 14) {
            // Cover and title open Now Playing; the artist name opens the artist.
            HStack(spacing: 10) {
                Button { model.perform(.toggleNowPlaying) } label: {
                    ArtworkImage(artwork: model.nowPlayingArtwork, size: 40, cornerRadius: 6, preferFull: true)
                }
                .buttonStyle(PressableStyle())
                VStack(alignment: .leading, spacing: 1) {
                    Button { model.perform(.toggleNowPlaying) } label: {
                        Text(player.trackID == nil ? "Not Playing" : player.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(PressableStyle())
                    if let track = model.currentTrack {
                        ArtistLink(model: model, track: track, font: .system(size: 11.5))
                    } else {
                        Text(player.trackID == nil ? "Pick something to play" : player.artist)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(width: roomy ? 230 : nil, alignment: .leading)
            .frame(maxWidth: roomy ? nil : .infinity, alignment: .leading)
            .help("Now Playing (⌘P)")

            Button { Task { await model.toggleFavourite(trackID: player.trackID ?? "") } } label: {
                Image(systemName: player.favorited ? "heart.fill" : "heart")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(IconButtonStyle(active: player.favorited, activeColor: accent))
            .disabled(player.trackID == nil)

            if roomy {
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    TransportControls(model: model, size: 30)
                    ProgressBar(model: model, height: 4)
                        .frame(maxWidth: 440)
                }
                .frame(minWidth: 240)
                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    Button { model.perform(.toggleShuffle) } label: { Image(systemName: "shuffle") }
                        .buttonStyle(IconButtonStyle(active: player.shuffle, activeColor: accent))
                        .help("Shuffle")
                    Button { model.perform(.cycleRepeat) } label: {
                        Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    }
                    .buttonStyle(IconButtonStyle(active: player.repeatMode != .off, activeColor: accent))
                    .help("Repeat")
                    Button { model.perform(.showQueue) } label: { Image(systemName: "list.bullet") }
                        .buttonStyle(IconButtonStyle(active: model.isQueueVisible, activeColor: accent))
                        .help("Queue (⌘U)")
                    VolumeSlider(model: model)
                        .frame(width: 96)
                }
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: 230, alignment: .trailing)
            } else {
                TransportControls(model: model, size: 28)
                Button { model.perform(.showQueue) } label: { Image(systemName: "list.bullet") }
                    .buttonStyle(IconButtonStyle(active: model.isQueueVisible, activeColor: accent))
                    .font(.system(size: 12.5, weight: .semibold))
                    .help("Queue (⌘U)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if !roomy {
                ProgressBar(model: model, height: 2, showTimes: false)
                    .frame(height: 6)
                    .padding(.horizontal, 14)
                    .offset(y: 1)
            }
        }
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .glassPanel(cornerRadius: 14, tint: accent)
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

struct TransportControls: View {
    let model: AppModel
    var size: CGFloat = 38

    var body: some View {
        HStack(spacing: size * 0.55) {
            Button { model.perform(.previousTrack) } label: { Image(systemName: "backward.fill") }
                .buttonStyle(IconButtonStyle())
                .font(.system(size: size * 0.42))
            Button { model.perform(.playPause) } label: {
                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace.downUp))
            }
            .buttonStyle(RoundButtonStyle(size: size, fill: .white, foreground: .black))
            Button { model.perform(.nextTrack) } label: { Image(systemName: "forward.fill") }
                .buttonStyle(IconButtonStyle())
                .font(.system(size: size * 0.42))
        }
    }
}

/// Song progress with a gradient fill. Interpolates locally between Music's
/// updates, so it moves smoothly without polling Music every second.
struct ProgressBar: View {
    let model: AppModel
    var height: CGFloat = 5
    var showTimes = true
    @State private var dragFraction: Double?
    @State private var hovering = false

    var body: some View {
        let player = model.player
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = max(player.duration, 1)
            let fraction = dragFraction ?? min(1, player.currentPosition(at: context.date) / duration)
            HStack(spacing: 10) {
                if showTimes {
                    Text(Format.duration(fraction * player.duration)).frame(width: 38, alignment: .trailing)
                }
                GeometryReader { geo in
                    let barHeight = hovering || dragFraction != nil ? height * 1.4 : height
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule()
                            .fill(LinearGradient(colors: [model.palette.accentColor.opacity(0.7), model.palette.accentColor],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(barHeight, geo.size.width * fraction))
                        if hovering || dragFraction != nil {
                            Circle().fill(.white)
                                .frame(width: barHeight * 2.2, height: barHeight * 2.2)
                                .offset(x: geo.size.width * fraction - barHeight * 1.1)
                                .shadow(radius: 2)
                        }
                    }
                    .frame(height: barHeight)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragFraction = min(1, max(0, $0.location.x / geo.size.width)) }
                        .onEnded { _ in
                            if let f = dragFraction {
                                Task {
                                    await model.seek(to: f * player.duration)
                                    dragFraction = nil
                                }
                            }
                        })
                    .animation(.snappy(duration: 0.15), value: hovering)
                }
                .frame(height: 14)
                .onHover { hovering = $0 }
                if showTimes {
                    Text(Format.duration(player.duration)).frame(width: 38, alignment: .leading)
                }
            }
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .disabled(player.trackID == nil)
    }
}

struct VolumeSlider: View {
    let model: AppModel
    @State private var dragValue: Double?

    var body: some View {
        let volume = dragValue ?? Double(model.player.volume)
        HStack(spacing: 6) {
            Image(systemName: volume == 0 ? "speaker.slash.fill" : volume < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.primary.opacity(0.8)).frame(width: geo.size.width * volume / 100)
                }
                .frame(height: 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragValue = min(100, max(0, $0.location.x / geo.size.width * 100)) }
                    .onEnded { _ in
                        if let v = dragValue {
                            Task {
                                await model.setVolume(Int(v))
                                dragValue = nil
                            }
                        }
                    })
            }
            .frame(height: 14)
        }
    }
}
