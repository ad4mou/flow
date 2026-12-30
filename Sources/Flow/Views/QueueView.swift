import SwiftUI

/// The queue, docked on the right of the main window (⌘U or the queue
/// button in the player bar). Shows the song that's playing and everything
/// coming up. Drag to reorder, double-click to play, right-click to remove.
struct QueuePanel: View {
    let model: AppModel

    var body: some View {
        let upcoming = model.upcomingTracks(limit: 300)
        let accent = model.palette.accentColor
        let canEdit = model.queue != nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Queue").font(.system(size: 15, weight: .semibold))
                Spacer()
                if canEdit && !upcoming.isEmpty {
                    Button("Clear") { model.clearQueue() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help("Remove everything after the current song")
                }
                Button { model.perform(.showQueue) } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle())
                    .font(.system(size: 11, weight: .semibold))
                    .help("Close (⌘U)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            if let track = model.currentTrack {
                sectionTitle("Now Playing")
                QueueRow(model: model, track: track, isCurrent: true, accent: accent)
                    .padding(.horizontal, 6)
            }

            sectionTitle(model.playingFromName.map { "Next from \($0)" } ?? "Next Up")

            if upcoming.isEmpty {
                Text(model.player.trackID == nil
                     ? "Nothing is playing. Play a playlist, an artist or a song."
                     : "Nothing queued after this song.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                Spacer()
            } else {
                List {
                    ForEach(Self.identified(upcoming), id: \.id) { item in
                        let (offset, track) = (item.offset, item.track)
                        QueueRow(model: model, track: track, isCurrent: false, accent: accent,
                                 onRemove: canEdit ? { model.removeFromQueue(offset: offset) } : nil)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .onTapGesture(count: 2) { Task { await model.playFromQueue(trackID: track.id) } }
                            .contextMenu {
                                Button("Play Now", systemImage: "play.fill") {
                                    Task { await model.playFromQueue(trackID: track.id) }
                                }
                                Button("Go to \(model.primaryArtist(of: track))", systemImage: "person.fill") {
                                    model.route = .artist(model.primaryArtist(of: track))
                                }
                                if canEdit {
                                    Divider()
                                    Button("Remove from Queue", systemImage: "minus.circle") {
                                        model.removeFromQueue(offset: offset)
                                    }
                                }
                            }
                    }
                    .onMove(perform: canEdit ? { model.moveInQueue(from: $0, to: $1) } : nil)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 44)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .glassPanel(cornerRadius: 14)
    }

    /// Stable row IDs: the song's ID plus which repeat of it this is, so
    /// rows keep their identity when songs are removed or moved.
    private static func identified(_ tracks: [Track]) -> [(id: String, offset: Int, track: Track)] {
        var seen: [String: Int] = [:]
        return tracks.enumerated().map { offset, track in
            let n = seen[track.id, default: 0]
            seen[track.id] = n + 1
            return ("\(track.id)#\(n)", offset, track)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }
}

private struct QueueRow: View {
    let model: AppModel
    let track: Track
    let isCurrent: Bool
    let accent: Color
    var onRemove: (() -> Void)? = nil
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            TrackArtwork(model: model, track: track, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(accent) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                Text(track.artist.isEmpty ? " " : track.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isCurrent {
                EqualizerBars(isPlaying: model.player.isPlaying, color: accent, height: 10)
            } else if hovering, let onRemove {
                Button(action: onRemove) { Image(systemName: "minus.circle") }
                    .buttonStyle(IconButtonStyle())
                    .font(.system(size: 12))
                    .help("Remove from Queue")
            } else {
                Text(Format.duration(track.duration))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.white.opacity(hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
