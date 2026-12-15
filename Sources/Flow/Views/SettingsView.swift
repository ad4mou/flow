import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            ShortcutsSettings()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 640, height: 600)
    }
}

/// Every action with its in-app and global shortcut, each rebindable.
private struct ShortcutsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(ShortcutAction.Group.allCases, id: \.self) { group in
                    Section(group.rawValue) {
                        ForEach(ShortcutAction.allCases.filter { $0.group == group }) { action in
                            ShortcutRow(action: action)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("“In Flow” works while Flow is active. “Anywhere” works from any app. Click a shortcut to record a new one; Delete clears it, Esc cancels.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restore Defaults") { model.settings.shortcuts = [:] }
            }
            .padding([.horizontal, .bottom], 20)
            .padding(.top, 8)
        }
    }
}

private struct ShortcutRow: View {
    @Environment(AppModel.self) private var model
    let action: ShortcutAction

    var body: some View {
        let binding = model.settings.binding(for: action)
        LabeledContent {
            HStack(spacing: 8) {
                ShortcutRecorder(combo: binding.app, conflict: conflict(binding.app, global: false)) { combo in
                    update { $0.app = combo }
                }
                ShortcutRecorder(combo: binding.global, conflict: conflict(binding.global, global: true),
                                 placeholder: "Anywhere…") { combo in
                    update { $0.global = combo }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(action.title(settings: model.settings))
                if model.failedGlobalShortcuts.contains(action) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("macOS refused this global shortcut; another app may already use it.")
                }
            }
        }
    }

    private func update(_ change: (inout ShortcutBinding) -> Void) {
        var binding = model.settings.binding(for: action)
        change(&binding)
        model.settings.setBinding(binding, for: action)
    }

    /// Name of another action already using the same combo, if any.
    private func conflict(_ combo: KeyCombo?, global: Bool) -> String? {
        guard let combo else { return nil }
        let other = ShortcutAction.allCases.first { other in
            guard other != action else { return false }
            let b = model.settings.binding(for: other)
            return (global ? b.global : b.app) == combo
        }
        return other?.title(settings: model.settings)
    }
}

/// A button that shows a shortcut and records a new one when clicked.
struct ShortcutRecorder: View {
    @Environment(AppModel.self) private var model
    let combo: KeyCombo?
    var conflict: String?
    var placeholder = "In Flow…"
    let onChange: (KeyCombo?) -> Void
    @State private var recording = false

    var body: some View {
        Button {
            recording ? stopRecording() : startRecording()
        } label: {
            Text(label)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(combo == nil && !recording ? .tertiary : .primary)
                .frame(width: 104)
        }
        .buttonStyle(.bordered)
        .tint(recording ? .accentColor : conflict != nil ? .orange : nil)
        .help(conflict.map { "Also used by “\($0)”" } ?? "Click to record a shortcut")
        .onDisappear { if recording { stopRecording() } }
    }

    private var label: String {
        if recording { return "Type keys…" }
        return combo?.displayString ?? placeholder
    }

    private func startRecording() {
        recording = true
        model.setKeyCapture { event in
            switch event.keyCode {
            case 53: // Escape
                stopRecording()
            case 51, 117: // Delete / Forward Delete
                onChange(nil)
                stopRecording()
            default:
                if let combo = KeyCombo(event: event) {
                    onChange(combo)
                    stopRecording()
                }
            }
            return true
        }
    }

    private func stopRecording() {
        recording = false
        model.setKeyCapture(nil)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        Form {
            Section {
                playlistPicker("Shuffle playlist", selection: $model.settings.mainPlaylist)
                playlistPicker("Favourites playlist", selection: $model.settings.favouritesPlaylist)
                playlistPicker("Quick-add playlist 1", selection: $model.settings.quickPlaylist1, editableOnly: true)
                playlistPicker("Quick-add playlist 2", selection: $model.settings.quickPlaylist2, editableOnly: true)
            } header: {
                Text("Playlists")
            } footer: {
                Text("Playlists are matched by name, so they keep working if Music or iCloud moves them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Sidebar") {
                ForEach(model.playlists.filter { $0.kind != .library && $0.specialKind != "Music" }) { playlist in
                    Toggle(playlist.name, isOn: Binding(
                        get: { !model.settings.hiddenPlaylists.contains(playlist.name) },
                        set: { shown in
                            model.settings.hiddenPlaylists.removeAll { $0 == playlist.name }
                            if !shown { model.settings.hiddenPlaylists.append(playlist.name) }
                        }
                    ))
                }
            }

            Section("Menu Bar") {
                Toggle("Show menu bar player", isOn: $model.settings.showMenuBarPlayer)
            }

            Section("Files") {
                LabeledContent("Settings") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.settings]) }
                }
                LabeledContent("Library cache") {
                    Button("Refresh Now") { model.perform(.refreshLibrary) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func playlistPicker(_ title: String, selection: Binding<String>, editableOnly: Bool = false) -> some View {
        let names = model.playlists
            .filter { editableOnly ? $0.isEditable : ($0.kind != .library && !$0.isFolder) }
            .map(\.name)
        let options = names.contains(selection.wrappedValue) ? names : [selection.wrappedValue] + names
        return Picker(title, selection: selection) {
            ForEach(options, id: \.self) { Text($0).tag($0) }
        }
    }
}
