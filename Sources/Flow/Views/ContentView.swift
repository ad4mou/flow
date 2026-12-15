import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        NavigationSplitView(columnVisibility: $model.columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 320)
        } detail: {
            TrackListView()
                .safeAreaInset(edge: .bottom, spacing: 0) { NowPlayingBar() }
        }
        .overlay(alignment: .top) { ToastView(toast: model.toast) }
        .overlay {
            if model.isQuickSearchPresented {
                QuickSearchView()
            }
        }
        .animation(.snappy(duration: 0.2), value: model.toast)
        .animation(.snappy(duration: 0.15), value: model.isQuickSearchPresented)
    }
}

/// A small HUD pill for action feedback.
struct ToastView: View {
    let toast: Toast?

    var body: some View {
        if let toast {
            Label(toast.message, systemImage: toast.symbol)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                .padding(.top, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(toast.id)
        }
    }
}
