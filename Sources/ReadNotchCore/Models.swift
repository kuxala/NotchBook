import Foundation

// MARK: - Audiobook Manifest (v1) — compatible with booksiveread scripts/audiobook output

public struct ManifestChapter: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let title: String
    public let file: String
    public let durationMs: Double
    public let firstSentence: Int
    public let lastSentence: Int

    public init(
        index: Int,
        title: String,
        file: String,
        durationMs: Double,
        firstSentence: Int,
        lastSentence: Int
    ) {
        self.index = index
        self.title = title
        self.file = file
        self.durationMs = durationMs
        self.firstSentence = firstSentence
        self.lastSentence = lastSentence
    }
}

public struct ManifestSentence: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { i }
    public let i: Int
    public let ch: Int
    public let startMs: Double
    public let endMs: Double
    public let charStart: Int
    public let page: Int?
    public let text: String
    public let para: Int?

    public init(
        i: Int,
        ch: Int,
        startMs: Double,
        endMs: Double,
        charStart: Int,
        page: Int? = nil,
        text: String,
        para: Int? = nil
    ) {
        self.i = i
        self.ch = ch
        self.startMs = startMs
        self.endMs = endMs
        self.charStart = charStart
        self.page = page
        self.text = text
        self.para = para
    }
}

public struct ManifestSection: Codable, Sendable, Equatable {
    public let title: String
    public let level: Int
    public let ch: Int
    public let sentence: Int

    public init(title: String, level: Int, ch: Int, sentence: Int) {
        self.title = title
        self.level = level
        self.ch = ch
        self.sentence = sentence
    }
}

public struct Manifest: Codable, Sendable, Equatable {
    public let version: Int
    public let title: String
    public let sourceFileType: String
    public let voiceModel: String
    public let voice: String
    public let totalDurationMs: Double
    public let totalChars: Int
    public let chapters: [ManifestChapter]
    public let sentences: [ManifestSentence]
    public let sections: [ManifestSection]?

    public init(
        version: Int = 1,
        title: String,
        sourceFileType: String = "epub",
        voiceModel: String = "local",
        voice: String = "default",
        totalDurationMs: Double,
        totalChars: Int,
        chapters: [ManifestChapter],
        sentences: [ManifestSentence],
        sections: [ManifestSection]? = nil
    ) {
        self.version = version
        self.title = title
        self.sourceFileType = sourceFileType
        self.voiceModel = voiceModel
        self.voice = voice
        self.totalDurationMs = totalDurationMs
        self.totalChars = totalChars
        self.chapters = chapters
        self.sentences = sentences
        self.sections = sections
    }
}

// MARK: - Reading Mode & Playback Constants

public enum ReadingMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case audio      // Play chapter MP3 (or built-in macOS Voice TTS when no MP3s) + word-by-word read-along
    case silent     // Muted audio clock drives word-by-word read-along (booksiveread Read Mode)
    case autoRead   // Pure WPM word-by-word pacer (works with or without MP3 files)

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .audio: return "Audio"
        case .silent: return "Silent"
        case .autoRead: return "Auto"
        }
    }

    public var iconName: String {
        switch self {
        case .audio: return "headphones"
        case .silent: return "speaker.slash"
        case .autoRead: return "text.cursor"
        }
    }
}

public enum GlassMaterialStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case frosted
    case ultraClear
    case ambientGlow

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .frosted: return "Frosted Glass"
        case .ultraClear: return "Ultra-Clear"
        case .ambientGlow: return "Glass with Glow"
        }
    }
}

public enum NotchThemePreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case amber
    case blue
    case purple
    case emerald
    case rose
    case monochrome

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .amber: return "Warm Amber"
        case .blue: return "Deep Blue"
        case .purple: return "Purple"
        case .emerald: return "Emerald"
        case .rose: return "Rose"
        case .monochrome: return "Monochrome"
        }
    }

    /// RGB tuple (0..1) for accent rendering in SwiftUI
    public var rgb: (Double, Double, Double) {
        switch self {
        case .amber: return (0.96, 0.65, 0.24)
        case .blue: return (0.29, 0.56, 0.98)
        case .purple: return (0.68, 0.42, 0.98)
        case .emerald: return (0.16, 0.78, 0.55)
        case .rose: return (0.96, 0.34, 0.48)
        case .monochrome: return (0.88, 0.89, 0.92)
        }
    }
}

public enum PlaybackConstants {
    public static let speeds: [Double] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    public static let skipSeconds: Double = 15
    public static let paragraphGapMs: Double = 700
    public static let minWPM: Int = 120
    public static let maxWPM: Int = 500
    public static let defaultWPM: Int = 240
}

// MARK: - Library Entry

public struct BookEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var title: String
    public var author: String
    /// Directory containing manifest.json (+ optional ch-NNN.mp3 & cover image), or nil for built-in demo.
    public var folderPath: String?
    /// Optional single text/markdown file path for imported plain-text books.
    public var textFilePath: String?
    /// Optional custom cover image path.
    public var coverImagePath: String?
    public var hasAudioFiles: Bool
    public var positionSentence: Int
    public var playbackSpeed: Double
    public var wpm: Int
    public var lastOpenedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        author: String = "",
        folderPath: String? = nil,
        textFilePath: String? = nil,
        coverImagePath: String? = nil,
        hasAudioFiles: Bool = false,
        positionSentence: Int = 0,
        playbackSpeed: Double = 1.0,
        wpm: Int = PlaybackConstants.defaultWPM,
        lastOpenedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.folderPath = folderPath
        self.textFilePath = textFilePath
        self.coverImagePath = coverImagePath
        self.hasAudioFiles = hasAudioFiles
        self.positionSentence = positionSentence
        self.playbackSpeed = playbackSpeed
        self.wpm = wpm
        self.lastOpenedAt = lastOpenedAt
    }
}
