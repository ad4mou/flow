import SwiftUI

/// The main window: background, sidebar, content, player bar.
///
/// It adapts to its size: below 1000 pt the sidebar shows covers only, below
/// 820 pt it hides, and in a really small window (about a quarter of the
/// screen) it becomes just the song, the controls and the queue.
struct RootView: View {
    let model: AppModel

    var body: some View {
        let theme = model.settings.theme

        GeometryReader { geo in
            let size = geo.size
            let compact = size.width < 560 || size.height < 430
            let showSidebar = !compact && !model.isSidebarHidden && size.width >= 820
            let narrowSidebar = size.width < 1000

            ZStack {
                BackgroundView(palette: model.palette, theme: theme, isActive: model.player.isPlaying)

                if compact {
                    CompactPlayerView(model: model)
                } else {
                    HStack(spacing: 0) {
                        if showSidebar {
                            SidebarView(model: model, collapsed: narrowSidebar)
                                .frame(width: narrowSidebar ? 68 : 232)
                                .padding([.top, .leading], 8)
                                .padding(.bottom, 72)
                                .transition(.move(edge: .leading).combined(with: .opacity))
                        }

                        ZStack {
                            switch model.route {
                            case .home:
                                HomeView(model: model)
                            case .songs, .playlist, .artist:
                                TrackListView(model: model)
                                    .id(model.route)
                            }
                        }
                        .transition(.opacity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(.easeOut(duration: 0.18), value: model.route)

                        if model.isQueueVisible {
                            QueuePanel(model: model)
                                .frame(width: size.width < 900 ? 260 : 300)
                                .padding([.top, .trailing], 8)
                                .padding(.bottom, 72)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }

                    VStack {
                        Spacer()
                        NowPlayingBar(model: model, width: size.width)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 8)
                    }

                    sidebarToggle(showing: showSidebar, enabled: size.width >= 820)
                }

                if model.isNowPlayingPresented {
                    NowPlayingView(model: model)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .zIndex(1)
                }

                // ⌘K inside Flow: the search bar opens in the window.
                if model.isQuickSearchPresented && model.searchPlacement == .window {
                    ZStack(alignment: .top) {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture { model.isQuickSearchPresented = false }
                        QuickSearchView(model: model)
                            .id(model.quickSearchSession)
                            .frame(maxWidth: min(680, size.width))
                            .padding(.top, size.height < 500 ? 0 : 40)
                    }
                    .transition(.opacity)
                    .zIndex(2)
                }

                VStack {
                    ToastView(toast: model.toast, accent: model.palette.accentColor)
                    Spacer()
                }
                .zIndex(3)
                .allowsHitTesting(false)
            }
            .animation(.snappy(duration: 0.25), value: showSidebar)
            .animation(.snappy(duration: 0.25), value: compact)
            .onChange(of: compact, initial: true) { _, compact in model.isCompactLayout = compact }
            .animation(.easeOut(duration: 0.12), value: model.isQuickSearchPresented)
        }
        .tint(model.palette.accentColor)
        .fontDesign(theme.fontDesign)
        .preferredColorScheme(theme.colorScheme)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: model.isNowPlayingPresented)
    }

    /// Sits next to the traffic lights, like Finder's sidebar button.
    private func sidebarToggle(showing: Bool, enabled: Bool) -> some View {
        VStack {
            HStack {
                Button { model.perform(.toggleSidebar) } label: {
                    Image(systemName: "sidebar.left").font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(IconButtonStyle(active: showing, activeColor: .primary))
                .disabled(!enabled)
                .help(enabled ? "Show/Hide Sidebar (⌘B)" : "Make the window wider to show the sidebar")
                Spacer()
            }
            Spacer()
        }
        .padding(.leading, 80)
        .padding(.top, 7)
        .ignoresSafeArea()
    }
}

/// A HUD pill for action feedback.
struct ToastView: View {
    let toast: Toast?
    let accent: Color

    var body: some View {
        if let toast {
            HStack(spacing: 8) {
                Image(systemName: toast.symbol)
                    .foregroundStyle(accent)
                Text(toast.message)
            }
            .font(.system(size: 12.5, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassCapsule()
            .shadow(color: .black.opacity(0.2), radius: 10, y: 3)
            .padding(.top, 14)
            .transition(.move(edge: .top).combined(with: .opacity))
            .id(toast.id)
        }
    }
}
