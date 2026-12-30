import SwiftUI

/// Navigation plus every playlist and folder, each with its own cover so
/// they're recognisable at a glance. Narrow windows show covers only;
/// ⌘B hides it.
struct SidebarView: View {
    let model: AppModel
    /// Covers only, no names (when the window is fairly narrow).
    var collapsed = false

    var body: some View {

        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 6)

            VStack(spacing: 2) {
                NavRow(model: model, title: "Home", symbol: "house.fill", route: .home, collapsed: collapsed)
                NavRow(model: model, title: "Songs", symbol: "music.note", route: .songs, collapsed: collapsed,
                       count: model.tracks.count)
                Button { model.perform(.quickSearch) } label: {
                    SidebarLabel(title: "Search", collapsed: collapsed, trailing: "⌘K") {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .buttonStyle(SidebarButtonStyle(selected: false))
            }
            .padding(.horizontal, 8)

            Divider().opacity(0.4).padding(.vertical, 10).padding(.horizontal, 14)

            if !collapsed {
                Text("Library")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.sidebarRoots) { playlist in
                        PlaylistSidebarRow(model: model, playlist: playlist, depth: 0, collapsed: collapsed)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)

            if model.isRefreshing || model.lastError != nil {
                HStack(spacing: 6) {
                    if model.isRefreshing { ProgressView().controlSize(.mini) }
                    if !collapsed {
                        Text(model.lastError ?? "Syncing with Music…").lineLimit(2)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(12)
            }
        }
        .glassPanel(cornerRadius: 14)
    }
}

private struct NavRow: View {
    let model: AppModel
    let title: String
    let symbol: String
    let route: Route
    let collapsed: Bool
    var count: Int? = nil

    var body: some View {
        let selected = model.route == route && !model.isNowPlayingPresented
        Button {
            model.isNowPlayingPresented = false
            model.route = route
        } label: {
            SidebarLabel(title: title, collapsed: collapsed, trailing: count.map(String.init)) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? model.palette.accentColor : .secondary)
                    .frame(width: 28, height: 28)
            }
        }
        .buttonStyle(SidebarButtonStyle(selected: selected))
        .help(title)
    }
}

/// A playlist row with its cover. Folders expand inline.
private struct PlaylistSidebarRow: View {
    let model: AppModel
    let playlist: Playlist
    let depth: Int
    let collapsed: Bool
    @State private var expanded = true
    @State private var editingStyle = false

    var body: some View {
        let selected = model.route == .playlist(playlist.id) && !model.isNowPlayingPresented
        let isPlaying = (model.queue?.playlistID ?? model.player.playlistID) == playlist.id && model.player.isPlaying

        VStack(spacing: 2) {
            Button {
                model.isNowPlayingPresented = false
                model.route = .playlist(playlist.id)
            } label: {
                SidebarLabel(title: playlist.name, collapsed: collapsed,
                             subtitle: subtitle, trailing: nil) {
                    PlaylistCover(model: model, playlist: playlist, size: 28)
                } accessory: {
                    if isPlaying {
                        EqualizerBars(isPlaying: true, color: model.palette.accentColor, height: 12)
                    } else if playlist.isFolder && !collapsed {
                        Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expanded ? 90 : 0))
                                .padding(6)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(expanded ? "Collapse" : "Expand")
                    }
                }
            }
            .buttonStyle(SidebarButtonStyle(selected: selected))
            .padding(.leading, collapsed ? 0 : CGFloat(depth) * 12)
            .help(playlist.name)
            .contextMenu {
                if !playlist.trackIDs.isEmpty {
                    Button("Shuffle", systemImage: "shuffle") { Task { await model.play(playlist: playlist, shuffled: true) } }
                    Button("Play in Order", systemImage: "list.number") { Task { await model.play(playlist: playlist, shuffled: false) } }
                    Divider()
                }
                Button("Customise Cover…", systemImage: "paintpalette") { editingStyle = true }
            }
            .popover(isPresented: $editingStyle, arrowEdge: .trailing) {
                PlaylistStyleEditor(model: model, playlist: playlist)
            }

            if playlist.isFolder && expanded {
                ForEach(model.sidebarChildren[playlist.id] ?? []) { child in
                    PlaylistSidebarRow(model: model, playlist: child, depth: depth + 1, collapsed: collapsed)
                }
            }
        }
    }

    private var subtitle: String {
        if playlist.isFolder {
            let count = model.sidebarChildren[playlist.id]?.count ?? 0
            return "Folder · \(count) playlists"
        }
        return "\(playlist.kind == .smart ? "Smart · " : "")\(playlist.trackIDs.count) songs"
    }
}

/// Icon + title (+ subtitle/trailing) row used across the sidebar.
private struct SidebarLabel<Icon: View, Accessory: View>: View {
    let title: String
    let collapsed: Bool
    var subtitle: String? = nil
    var trailing: String?
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder var accessory: () -> Accessory

    init(title: String, collapsed: Bool, subtitle: String? = nil, trailing: String?,
         @ViewBuilder icon: @escaping () -> Icon,
         @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.collapsed = collapsed
        self.subtitle = subtitle
        self.trailing = trailing
        self.icon = icon
        self.accessory = accessory
    }

    var body: some View {
        HStack(spacing: 10) {
            icon()
            if !collapsed {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing).font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                }
                accessory()
            } else {
                accessory().frame(width: 0).hidden()
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
    }
}

struct SidebarButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        StyledBody(configuration: configuration, selected: selected)
    }

    private struct StyledBody: View {
        let configuration: Configuration
        let selected: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(.white.opacity(hovering ? 0.05 : 0)))
                }
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { hovering = $0 }
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}
