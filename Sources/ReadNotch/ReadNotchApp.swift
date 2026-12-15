import AppKit
import Carbon.HIToolbox
import ReadNotchCore
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
final class ReadNotchAppDelegate: NSObject, NSApplicationDelegate {
    private var engine: PlaybackEngine!
    private var notchController: NotchPanelController!
    private var hookServer: AgentHookServer?
    private var hotKeyManager: GlobalHotKeyManager?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = ReadNotchAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let engine = PlaybackEngine()
        self.engine = engine

        let overlay = NotchOverlayView(
            engine: engine,
            onOpenFolderPicker: { [weak self] in self?.presentAudiobookFolderPicker() },
            onOpenSettings: { [weak self] in self?.openSettingsWindow() }
        )
        let notchController = NotchPanelController(engine: engine, rootView: AnyView(overlay))
        self.notchController = notchController

        engine.onNotchLayoutChanged = { [weak notchController] in
            notchController?.updateLayout(animated: true)
        }

        setupMenuBarItem()
        setupGlobalHotKeys()
        startHookServer()
        notchController.show()

        // Briefly expand on first launch so the user sees it immediately
        engine.setExpanded(true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.persistState()
        hotKeyManager?.unregisterAll()
        hookServer?.stop()
    }

    private func setupGlobalHotKeys() {
        let manager = GlobalHotKeyManager()
        let mods = UInt32(optionKey | cmdKey)
        // ⌥⌘B — Expand / Collapse NotchBook (great for MX Master 4S thumb button!)
        manager.register(id: 1, keyCode: UInt32(kVK_ANSI_B), modifiers: mods) { [weak self] in
            self?.engine.toggleExpanded()
        }
        // ⌥⌘P — Global Play / Pause without leaving terminal
        manager.register(id: 2, keyCode: UInt32(kVK_ANSI_P), modifiers: mods) { [weak self] in
            self?.engine.togglePlay()
        }
        // ⌥⌘S — Instant Bookmark / Save current passage to Markdown
        manager.register(id: 3, keyCode: UInt32(kVK_ANSI_S), modifiers: mods) { [weak self] in
            self?.engine.bookmarkCurrentPassage()
        }
        self.hotKeyManager = manager
    }

    // MARK: - Menu Bar

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "book.closed.fill", accessibilityDescription: "ReadNotch")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let titleItem = NSMenuItem(title: "\(engine.manifest.title) (\(String(format: "%.1f%%", engine.bookProgress.percent)))", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        menu.addItem(makeItem(engine.isExpanded ? "Collapse Notch (⌥⌘B)" : "Expand Notch (⌥⌘B)", action: #selector(toggleNotch)))
        menu.addItem(makeItem(engine.isPlaying ? "Pause Reading (⌥⌘P)" : "Play / Auto-Read (⌥⌘P)", action: #selector(togglePlay)))
        menu.addItem(makeItem("Save Passage to Markdown (⌥⌘S)", action: #selector(bookmarkPassageAction)))
        menu.addItem(makeItem("Open Highlights Markdown", action: #selector(openBookmarksFileAction)))
        menu.addItem(makeItem(engine.isAgentRunning ? "Stop Agent Wait Mode" : "Start Agent Wait Mode", action: #selector(toggleAgent)))

        menu.addItem(.separator())
        menu.addItem(makeItem("Upload Audiobook Folder…", action: #selector(uploadFolderAction)))
        menu.addItem(makeItem("Import Text / Markdown…", action: #selector(importTextAction)))

        // Display target submenu
        let displayMenu = NSMenu()
        for mode in DisplayTargetMode.allCases {
            let item = NSMenuItem(title: mode.label, action: #selector(selectDisplayMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = engine.preferences.displayMode == mode ? .on : .off
            displayMenu.addItem(item)
        }
        let displayRoot = NSMenuItem(title: "Notch Display", action: nil, keyEquivalent: "")
        displayRoot.submenu = displayMenu
        menu.addItem(displayRoot)

        // Theme color submenu
        let themeMenu = NSMenu()
        for preset in NotchThemePreset.allCases {
            let item = NSMenuItem(title: preset.label, action: #selector(selectTheme(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            item.state = engine.preferences.theme == preset ? .on : .off
            themeMenu.addItem(item)
        }
        let themeRoot = NSMenuItem(title: "Theme Color", action: nil, keyEquivalent: "")
        themeRoot.submenu = themeMenu
        menu.addItem(themeRoot)

        // Glass material submenu
        let glassMenu = NSMenu()
        for style in GlassMaterialStyle.allCases {
            let item = NSMenuItem(title: style.label, action: #selector(selectGlassStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = engine.preferences.glassStyle == style ? .on : .off
            glassMenu.addItem(item)
        }
        let glassRoot = NSMenuItem(title: "Glass Material", action: nil, keyEquivalent: "")
        glassRoot.submenu = glassMenu
        menu.addItem(glassRoot)

        menu.addItem(.separator())
        menu.addItem(makeItem("Library & Settings…", action: #selector(openSettingsAction)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quit ReadNotch", action: #selector(quitApp), key: "q"))
    }

    private func makeItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func toggleNotch() {
        engine.toggleExpanded()
    }

    @objc private func togglePlay() {
        engine.togglePlay()
    }

    @objc private func bookmarkPassageAction() {
        engine.bookmarkCurrentPassage()
    }

    @objc private func openBookmarksFileAction() {
        let path = engine.preferences.bookmarksMarkdownPath
        if !FileManager.default.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? "# NotchBook Highlights\n\n".write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func toggleAgent() {
        engine.toggleManualAgentSession()
    }

    @objc private func uploadFolderAction() {
        presentAudiobookFolderPicker()
    }

    @objc private func importTextAction() {
        presentTextFilePicker()
    }

    @objc private func openSettingsAction() {
        openSettingsWindow()
    }

    @objc private func selectDisplayMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DisplayTargetMode(rawValue: raw) else { return }
        engine.preferences.displayMode = mode
        engine.persistState()
        notchController.updateLayout(animated: false)
    }

    @objc private func selectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = NotchThemePreset(rawValue: raw) else { return }
        engine.preferences.theme = preset
        engine.persistState()
    }

    @objc private func selectGlassStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = GlassMaterialStyle(rawValue: raw) else { return }
        engine.preferences.glassStyle = style
        engine.persistState()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - File Pickers & Settings Window

    func presentAudiobookFolderPicker() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose Audiobook Folder (manifest.json + ch-NNN.mp3)"
        panel.message = "Select a folder produced by booksiveread's audiobook script, or a manifest.json / .txt / .md file."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.folder, .json, .plainText]

        if panel.runModal() == .OK, let url = panel.url {
            engine.importDroppedURL(url)
        }
    }

    func presentTextFilePicker() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Import Text or Markdown Book"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            engine.importTextFile(url: url)
        }
    }

    func presentCoverPicker() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Choose Cover Image"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]

        if panel.runModal() == .OK, let url = panel.url {
            engine.setCustomCover(url: url)
        }
    }

    func presentBookmarksFilePicker() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.title = "Choose Highlights Markdown File"
        panel.message = "Pick an existing .md file (e.g. inside your Obsidian vault) or create a new one."
        panel.nameFieldStringValue = URL(fileURLWithPath: engine.preferences.bookmarksMarkdownPath).lastPathComponent
        panel.allowedContentTypes = [.plainText]

        if panel.runModal() == .OK, let url = panel.url {
            engine.preferences.bookmarksMarkdownPath = url.path
            engine.persistState()
        }
    }

    func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsWindowView(
            engine: engine,
            onOpenFolderPicker: { [weak self] in self?.presentAudiobookFolderPicker() },
            onOpenTextPicker: { [weak self] in self?.presentTextFilePicker() },
            onOpenCoverPicker: { [weak self] in self?.presentCoverPicker() },
            onChooseBookmarksFile: { [weak self] in self?.presentBookmarksFilePicker() },
            onOpenBookmarksFile: { [weak self] in self?.openBookmarksFileAction() },
            onDisplayPreferenceChanged: { [weak self] in self?.notchController.updateLayout(animated: false) }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "ReadNotch — Library & Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        self.settingsWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Local Agent Hook Server

    private func startHookServer() {
        let engineRef = self.engine!
        let server = AgentHookServer(
            port: engine.preferences.hookPort,
            onStart: { name in
                Task { @MainActor in
                    engineRef.startAgentSession(name: name)
                }
            },
            onStop: {
                Task { @MainActor in
                    engineRef.stopAgentSession()
                }
            },
            onToggle: {
                Task { @MainActor in
                    engineRef.toggleManualAgentSession()
                }
            },
            onBookmark: {
                await MainActor.run {
                    engineRef.bookmarkCurrentPassage()
                }
            },
            statusProvider: {
                await MainActor.run {
                    let title = engineRef.manifest.title.replacingOccurrences(of: "\"", with: "\\\"")
                    let percent = engineRef.bookProgress.percent
                    return #"{"title":"\#(title)","percent":\#(percent),"playing":\#(engineRef.isPlaying),"agentRunning":\#(engineRef.isAgentRunning),"mode":"\#(engineRef.readingMode.rawValue)"}"#
                }
            }
        )
        server.start()
        self.hookServer = server
    }
}

extension ReadNotchAppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }
}
