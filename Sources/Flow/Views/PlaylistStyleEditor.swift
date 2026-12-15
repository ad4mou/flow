import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Popover for giving a playlist a memorable cover: an image of your own,
/// an album mosaic, or a symbol or emoji on one of a dozen gradients.
struct PlaylistStyleEditor: View {
    let model: AppModel
    let playlist: Playlist

    var body: some View {
        let style = model.style(for: playlist)

        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                PlaylistCover(model: model, playlist: playlist, size: 72)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                    .animation(.snappy, value: style)
                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.name).font(.headline).lineLimit(1)
                    Picker("Style", selection: binding(\.kind)) {
                        ForEach(PlaylistStyle.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            switch style.kind {
            case .symbol:
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 8), spacing: 6) {
                    ForEach(PlaylistStyle.symbols, id: \.self) { symbol in
                        Button { update { $0.symbol = symbol } } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(style.symbol == symbol ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.quaternary),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            case .emoji:
                HStack {
                    Text("Emoji")
                    TextField("🎧", text: Binding(
                        get: { style.emoji },
                        set: { value in
                            // Keep only the last character typed (emoji are single Characters).
                            if let last = value.last { update { $0.emoji = String(last) } }
                        }
                    ))
                    .font(.title2)
                    .frame(width: 60)
                    Text("Press ⌃⌘Space for the emoji picker").font(.caption).foregroundStyle(.secondary)
                }
            case .image:
                HStack {
                    Text(CoverImages.exists(for: playlist.id) ? "Uses a cover image." : "No cover image yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose Image…") { chooseImage() }
                }
            case .mosaic:
                Text("Uses the album art of the first four songs.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if style.kind == .symbol || style.kind == .emoji {
                Text("Colour").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 8), spacing: 6) {
                    ForEach(PlaylistStyle.gradients.indices, id: \.self) { index in
                        let colors = PlaylistStyle.gradients[index].map { RGB(hex: $0).color }
                        Button { update { $0.gradient = index } } label: {
                            Circle()
                                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(.white, lineWidth: style.gradient == index ? 2.5 : 0))
                                .frame(width: 34, height: 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Reset to Automatic") { model.setStyle(nil, for: playlist) }
                    .disabled(model.settings.playlistStyles[playlist.id] == nil)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<PlaylistStyle, T>) -> Binding<T> {
        Binding(
            get: { model.style(for: playlist)[keyPath: keyPath] },
            set: { value in update { $0[keyPath: keyPath] = value } }
        )
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a cover for \(playlist.name)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if CoverImages.set(url, for: playlist.id) {
            update { $0.kind = .image }
            model.coverVersion += 1
        }
    }

    private func update(_ change: (inout PlaylistStyle) -> Void) {
        var style = model.style(for: playlist)
        change(&style)
        model.setStyle(style, for: playlist)
    }
}
