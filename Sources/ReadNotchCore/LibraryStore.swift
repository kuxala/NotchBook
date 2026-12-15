import Foundation

public struct AppPreferences: Codable, Sendable, Equatable {
    public var displayMode: DisplayTargetMode
    public var glassStyle: GlassMaterialStyle
    public var theme: NotchThemePreset
    public var autoExpandOnAgent: Bool
    public var autoPlayOnAgent: Bool
    public var autoCollapseOnAgentDone: Bool
    public var hookPort: UInt16
    public var defaultWPM: Int
    public var bookmarksMarkdownPath: String

    public init(
        displayMode: DisplayTargetMode = .activeScreen,
        glassStyle: GlassMaterialStyle = .ambientGlow,
        theme: NotchThemePreset = .amber,
        autoExpandOnAgent: Bool = true,
        autoPlayOnAgent: Bool = true,
        autoCollapseOnAgentDone: Bool = true,
        hookPort: UInt16 = 47891,
        defaultWPM: Int = PlaybackConstants.defaultWPM,
        bookmarksMarkdownPath: String = BookmarkStore.defaultMarkdownPath
    ) {
        self.displayMode = displayMode
        self.glassStyle = glassStyle
        self.theme = theme
        self.autoExpandOnAgent = autoExpandOnAgent
        self.autoPlayOnAgent = autoPlayOnAgent
        self.autoCollapseOnAgentDone = autoCollapseOnAgentDone
        self.hookPort = hookPort
        self.defaultWPM = defaultWPM
        self.bookmarksMarkdownPath = bookmarksMarkdownPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.displayMode = try c.decodeIfPresent(DisplayTargetMode.self, forKey: .displayMode) ?? .activeScreen
        self.glassStyle = try c.decodeIfPresent(GlassMaterialStyle.self, forKey: .glassStyle) ?? .ambientGlow
        self.theme = try c.decodeIfPresent(NotchThemePreset.self, forKey: .theme) ?? .amber
        self.autoExpandOnAgent = try c.decodeIfPresent(Bool.self, forKey: .autoExpandOnAgent) ?? true
        self.autoPlayOnAgent = try c.decodeIfPresent(Bool.self, forKey: .autoPlayOnAgent) ?? true
        self.autoCollapseOnAgentDone = try c.decodeIfPresent(Bool.self, forKey: .autoCollapseOnAgentDone) ?? true
        self.hookPort = try c.decodeIfPresent(UInt16.self, forKey: .hookPort) ?? 47891
        self.defaultWPM = try c.decodeIfPresent(Int.self, forKey: .defaultWPM) ?? PlaybackConstants.defaultWPM
        self.bookmarksMarkdownPath = try c.decodeIfPresent(String.self, forKey: .bookmarksMarkdownPath) ?? BookmarkStore.defaultMarkdownPath
    }
}

public enum DisplayTargetMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case activeScreen
    case mainScreen
    case builtInNotch
    case externalMonitor

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .activeScreen: return "Active Screen (Follows Cursor)"
        case .mainScreen: return "Primary Display"
        case .builtInNotch: return "MacBook Built-in Notch"
        case .externalMonitor: return "External Monitor (e.g. 34\" Ultrawide)"
        }
    }
}

public struct PersistedState: Codable, Sendable {
    public var books: [BookEntry]
    public var activeBookId: UUID?
    public var readingMode: ReadingMode
    public var preferences: AppPreferences

    public init(
        books: [BookEntry] = [],
        activeBookId: UUID? = nil,
        readingMode: ReadingMode = .autoRead,
        preferences: AppPreferences = AppPreferences()
    ) {
        self.books = books
        self.activeBookId = activeBookId
        self.readingMode = readingMode
        self.preferences = preferences
    }
}

public final class LibraryStore: Sendable {
    public let storageURL: URL

    public init(directoryURL: URL? = nil) {
        if let dir = directoryURL {
            self.storageURL = dir.appendingPathComponent("state.json")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let folder = appSupport.appendingPathComponent("ReadNotch", isDirectory: true)
            self.storageURL = folder.appendingPathComponent("state.json")
        }
    }

    public func load() -> PersistedState {
        guard let data = try? Data(contentsOf: storageURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return PersistedState()
        }
        return state
    }

    public func save(_ state: PersistedState) {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
