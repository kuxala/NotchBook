import AppKit
import ReadNotchCore
import SwiftUI

struct SettingsWindowView: View {
    @Bindable var engine: PlaybackEngine
    let onOpenFolderPicker: () -> Void
    let onOpenTextPicker: () -> Void
    let onOpenCoverPicker: () -> Void
    let onChooseBookmarksFile: () -> Void
    let onOpenBookmarksFile: () -> Void
    let onDisplayPreferenceChanged: () -> Void

    @State private var copiedHook = false

    private var hookSnippet: String {
        """
        # Add to ~/.claude/settings.json hooks (or wrap any CLI command):
        curl -s "http://127.0.0.1:\(engine.preferences.hookPort)/agent/start?name=Claude"
        curl -s "http://127.0.0.1:\(engine.preferences.hookPort)/agent/stop"
        """
    }

    var body: some View {
        TabView {
            libraryTab
                .tabItem { Label("Library", systemImage: "books.vertical") }

            behaviorTab
                .tabItem { Label("Notch & Agent", systemImage: "sparkles") }
        }
        .padding(16)
        .frame(width: 480, height: 390)
    }

    private var libraryTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    onOpenFolderPicker()
                } label: {
                    Label("Upload Audiobook Folder", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onOpenTextPicker()
                } label: {
                    Label("Import .txt / .md", systemImage: "doc.text")
                }

                Button {
                    onOpenCoverPicker()
                } label: {
                    Label("Set Cover", systemImage: "photo")
                }
            }

            Text("Supports booksiveread audiobook folders (manifest.json + ch-NNN.mp3) and plain text/Markdown files. You can also drag & drop a folder directly onto the notch.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let err = engine.lastImportError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            List {
                Section("Loaded Books") {
                    if engine.books.isEmpty {
                        Text("No imported books yet — using built-in Meditations sample.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(engine.books) { book in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.title)
                                        .fontWeight(book.id == engine.loadedBook.entry.id ? .semibold : .regular)
                                    Text(book.hasAudioFiles ? "Audiobook (Audio + Read-Along)" : "Text (WPM Auto-Reader)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if book.id == engine.loadedBook.entry.id {
                                    Text("Active")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.18), in: Capsule())
                                } else {
                                    Button("Open") {
                                        engine.selectBook(book)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                Section("Built-in") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Meditations (Sample)")
                            Text("Instant WPM Auto-Reader demo")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Load Demo") {
                            engine.loadDemoBook()
                        }
                        .controlSize(.small)
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private var behaviorTab: some View {
        Form {
            Section("Appearance — Liquid Glass & Theme") {
                Picker("Glass Material", selection: Binding(
                    get: { engine.preferences.glassStyle },
                    set: { next in
                        engine.preferences.glassStyle = next
                        engine.persistState()
                    }
                )) {
                    ForEach(GlassMaterialStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Text("Theme")
                    Spacer()
                    ForEach(NotchThemePreset.allCases) { preset in
                        Button {
                            engine.preferences.theme = preset
                            engine.persistState()
                        } label: {
                            Circle()
                                .fill(preset.accentColor)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary, lineWidth: engine.preferences.theme == preset ? 2 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(preset.label)
                    }
                }
            }

            Section("Display Placement") {
                Picker("Show Notch On", selection: Binding(
                    get: { engine.preferences.displayMode },
                    set: { next in
                        engine.preferences.displayMode = next
                        engine.persistState()
                        onDisplayPreferenceChanged()
                    }
                )) {
                    ForEach(DisplayTargetMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            }

            Section("When AI Agent Runs") {
                Toggle("Auto-expand notch when agent starts", isOn: Binding(
                    get: { engine.preferences.autoExpandOnAgent },
                    set: { engine.preferences.autoExpandOnAgent = $0; engine.persistState() }
                ))
                Toggle("Auto-start reading / audio when agent starts", isOn: Binding(
                    get: { engine.preferences.autoPlayOnAgent },
                    set: { engine.preferences.autoPlayOnAgent = $0; engine.persistState() }
                ))
                Toggle("Auto-collapse when agent finishes", isOn: Binding(
                    get: { engine.preferences.autoCollapseOnAgentDone },
                    set: { engine.preferences.autoCollapseOnAgentDone = $0; engine.persistState() }
                ))
            }

            Section("Global Hotkeys (MX Master / Keyboard)") {
                HStack {
                    Text("Expand / Collapse Notch")
                    Spacer()
                    Text("⌥⌘B")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
                HStack {
                    Text("Save quote to Markdown")
                    Spacer()
                    Text("⌥⌘S")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
                HStack {
                    Text("Global Play / Pause")
                    Spacer()
                    Text("⌥⌘P")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }
                Text("Tip: Bind your MX Master 4S thumb button in Logi Options+ to ⌥⌘B to pop NotchBook open and tuck it away from any app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(engine.preferences.bookmarksMarkdownPath)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack {
                    Button("Choose .md File…", action: onChooseBookmarksFile)
                    Button("Open Highlights.md", action: onOpenBookmarksFile)
                    Spacer()
                    Button("Test Save Now") {
                        engine.bookmarkCurrentPassage()
                    }
                }
            }

            Section("Local Agent Hook (127.0.0.1:\(engine.preferences.hookPort))") {
                Text(hookSnippet)
                    .font(.system(size: 10.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(6)
                    .background(Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                HStack {
                    Button(copiedHook ? "Copied!" : "Copy Hook Commands") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(hookSnippet, forType: .string)
                        copiedHook = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            copiedHook = false
                        }
                    }

                    Spacer()

                    Button(engine.isAgentRunning ? "Stop Test Agent" : "Test Agent Trigger") {
                        engine.toggleManualAgentSession()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
