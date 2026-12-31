import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            AppearanceSettings(model: model)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            ShortcutsSettings(model: model)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
            GeneralSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 680, height: 640)
        .tint(model.palette.accentColor)
    }
}

// MARK: - Appearance

private struct AppearanceSettings: View {
    let model: AppModel

    var body: some View {
        let theme = model.settings.theme

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Theme") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                        ForEach(ThemePreset.all) { preset in
                            ThemeCard(preset: preset, selected: theme.presetID == preset.id,
                                      livePalette: model.palette) {
                                update { $0.presetID = preset.id }
                            }
                        }
                    }
                    Text("“Album” repaints the whole app with the colours of the song that's playing.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                section("Accent Colour") {
                    HStack(spacing: 10) {
                        swatch(nil, selected: theme.accentHex == nil)
                        ForEach(AccentSwatches.all, id: \.self) { hex in
                            swatch(hex, selected: theme.accentHex == hex)
                        }
                        ColorPicker("", selection: Binding(
                            get: { theme.accentHex.map { RGB(hex: $0).color } ?? model.palette.accentColor },
                            set: { color in update { $0.accentHex = RGB(color).hex } }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        .help("Custom colour")
                    }
                }

                section("Background") {
                    Toggle("Animate background", isOn: bind(\.animatedBackground))
                    HStack {
                        Text("Calm")
                        Slider(value: bind(\.vividness), in: 0...1)
                        Text("Vivid")
                    }
                    .font(.callout)
                }

                section("Style") {
                    Picker("Appearance", selection: bind(\.appearance)) {
                        Text("Dark").tag(ThemeSettings.Appearance.dark)
                        Text("Light").tag(ThemeSettings.Appearance.light)
                        Text("System").tag(ThemeSettings.Appearance.system)
                    }
                    .pickerStyle(.segmented)
                    Picker("Font", selection: bind(\.fontStyle)) {
                        Text("Rounded").tag(ThemeSettings.FontStyle.rounded)
                        Text("Standard").tag(ThemeSettings.FontStyle.standard)
                        Text("Serif").tag(ThemeSettings.FontStyle.serif)
                        Text("Mono").tag(ThemeSettings.FontStyle.mono)
                    }
                    .pickerStyle(.segmented)
                    Picker("Song rows", selection: bind(\.density)) {
                        Text("Compact").tag(ThemeSettings.Density.compact)
                        Text("Comfortable").tag(ThemeSettings.Density.comfortable)
                        Text("Roomy").tag(ThemeSettings.Density.roomy)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Show album art in song lists", isOn: bind(\.showArtworkInList))
                }

                Text("Tip: right-click any playlist in the sidebar → Customise Cover… to give it a symbol, emoji or colour.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
    }

    private func swatch(_ hex: String?, selected: Bool) -> some View {
        Button { update { $0.accentHex = hex } } label: {
            ZStack {
                if let hex {
                    Circle().fill(RGB(hex: hex).color)
                } else {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                                  center: .center))
                    Text("A").font(.caption2.weight(.black)).foregroundStyle(.white)
                }
            }
            .frame(width: 24, height: 24)
            .overlay(Circle().strokeBorder(.primary, lineWidth: selected ? 2 : 0).padding(-3))
        }
        .buttonStyle(.plain)
        .help(hex == nil ? "Automatic (from theme or album)" : hex!)
    }

    private func bind<T>(_ keyPath: WritableKeyPath<ThemeSettings, T>) -> Binding<T> {
        Binding(get: { model.settings.theme[keyPath: keyPath] },
                set: { value in update { $0[keyPath: keyPath] = value } })
    }

    private func update(_ change: (inout ThemeSettings) -> Void) {
        var theme = model.settings.theme
        change(&theme)
        withAnimation(.easeInOut(duration: 0.4)) { model.settings.theme = theme }
    }
}

/// A small live preview of a theme's gradient.
private struct ThemeCard: View {
    let preset: ThemePreset
    let selected: Bool
    let livePalette: Palette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                    let colors = preset.isDynamic ? livePalette.colors : preset.colors
                    MeshGradient(width: 2, height: 2, points: [[0, 0], [1, 0], [0, 1], [1, 1]],
                                 colors: colors.prefix(4).map(\.color))
                    if preset.isDynamic {
                        Image(systemName: "sparkles").foregroundStyle(.white).padding(8)
                    }
                    Circle().fill(preset.isDynamic ? livePalette.accent.color : preset.accent.color)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.5))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.1)),
                                  lineWidth: selected ? 3 : 1))
                Text(preset.name).font(.callout.weight(selected ? .bold : .regular))
            }
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - Shortcuts

/// Every action with its in-app and global shortcut, each rebindable.
private struct ShortcutsSettings: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ForEach(ShortcutAction.Group.allCases, id: \.self) { group in
                    Section(group.rawValue) {
                        ForEach(ShortcutAction.allCases.filter { $0.group == group }) { action in
                            ShortcutRow(model: model, action: action)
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
    let model: AppModel
    let action: ShortcutAction

    var body: some View {
        let binding = model.settings.binding(for: action)
        LabeledContent {
            HStack(spacing: 8) {
                ShortcutRecorder(model: model, combo: binding.app, conflict: conflict(binding.app, global: false)) { combo in
                    update { $0.app = combo }
                }
                ShortcutRecorder(model: model, combo: binding.global, conflict: conflict(binding.global, global: true),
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
    let model: AppModel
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

// MARK: - General

private struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                playlistPicker("Shuffle playlist", \.mainPlaylist, unset: "Whole library")
                playlistPicker("Favourites playlist", \.favouritesPlaylist, unset: "Automatic")
                playlistPicker("Quick-add playlist 1", \.quickPlaylist1, unset: "None", editableOnly: true)
                playlistPicker("Quick-add playlist 2", \.quickPlaylist2, unset: "None", editableOnly: true)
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
                Toggle("Show menu bar player", isOn: Binding(
                    get: { model.settings.showMenuBarPlayer },
                    set: { model.settings.showMenuBarPlayer = $0 }
                ))
            }

            Section("Mini Player") {
                LabeledContent("Position") {
                    Button("Reset to Bottom Right") { PanelPlacement.reset() }
                }
            }

            Section("Files") {
                LabeledContent("Settings") {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.settings]) }
                }
                LabeledContent("Library cache") {
                    Button("Refresh Now") { model.perform(.refreshLibrary) }
                }
                // Flow has no Dock icon or menu bar item by default; ⌘Q also works.
                LabeledContent("Flow") {
                    Button("Quit Flow") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func playlistPicker(_ title: String, _ keyPath: WritableKeyPath<AppSettings, String>,
                                unset: String, editableOnly: Bool = false) -> some View {
        let names = model.playlists
            .filter { editableOnly ? $0.isEditable : ($0.kind != .library && !$0.isFolder) }
            .map(\.name)
        let current = model.settings[keyPath: keyPath]
        let options = [""] + (current.isEmpty || names.contains(current) ? names : [current] + names)
        return Picker(title, selection: Binding(
            get: { model.settings[keyPath: keyPath] },
            set: { model.settings[keyPath: keyPath] = $0 }
        )) {
            ForEach(options, id: \.self) { Text($0.isEmpty ? unset : $0).tag($0) }
        }
    }
}
