import Foundation

// MARK: - Importer for booksiveread audiobook folders (manifest.json + ch-NNN.mp3) and plain-text/markdown books

public enum BookImportError: Error, LocalizedError, Sendable {
    case manifestNotFound(String)
    case emptyBook
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .manifestNotFound(let path):
            return "No manifest.json found in \(path)"
        case .emptyBook:
            return "The selected book contains no readable text."
        case .unreadableFile(let path):
            return "Could not read file at \(path)"
        }
    }
}

public struct LoadedBook: Sendable {
    public let entry: BookEntry
    public let manifest: Manifest
    public let layout: ParagraphLayout
    public let audioFolderURL: URL?

    public init(entry: BookEntry, manifest: Manifest, audioFolderURL: URL?) {
        self.entry = entry
        self.manifest = manifest
        self.layout = ReadAlong.buildParagraphLayout(manifest: manifest)
        self.audioFolderURL = audioFolderURL
    }

    public func audioURL(for chapter: ManifestChapter) -> URL? {
        guard let folder = audioFolderURL else { return nil }
        let url = folder.appendingPathComponent(chapter.file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

public enum BookLoader {
    private static let coverFileNames = [
        "cover.jpg", "cover.jpeg", "cover.png", "cover.webp",
        "Cover.jpg", "Cover.png", "folder.jpg"
    ]

    /// Load a booksiveread audiobook folder containing `manifest.json` (and optional `ch-NNN.mp3` files).
    public static func loadAudiobookFolder(at url: URL, existingEntry: BookEntry? = nil) throws -> LoadedBook {
        var folderURL = url
        if url.lastPathComponent == "manifest.json" {
            folderURL = url.deletingLastPathComponent()
        }
        let manifestURL = folderURL.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw BookImportError.manifestNotFound(folderURL.path)
        }
        let data = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard !manifest.sentences.isEmpty else {
            throw BookImportError.emptyBook
        }

        let hasAudio = manifest.chapters.contains { chapter in
            FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(chapter.file).path)
        }

        let detectedCover = existingEntry?.coverImagePath ?? coverFileNames
            .map { folderURL.appendingPathComponent($0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }?.path

        var entry = existingEntry ?? BookEntry(
            title: manifest.title,
            folderPath: folderURL.path,
            coverImagePath: detectedCover,
            hasAudioFiles: hasAudio
        )
        entry.title = manifest.title
        entry.folderPath = folderURL.path
        entry.hasAudioFiles = hasAudio
        if entry.coverImagePath == nil {
            entry.coverImagePath = detectedCover
        }
        entry.positionSentence = min(max(entry.positionSentence, 0), manifest.sentences.count - 1)
        entry.lastOpenedAt = Date()

        return LoadedBook(entry: entry, manifest: manifest, audioFolderURL: hasAudio ? folderURL : nil)
    }

    /// Build a Manifest from a plain-text or Markdown file so Auto-Reader works on any `.txt` or `.md` book.
    public static func loadTextFile(at url: URL, existingEntry: BookEntry? = nil) throws -> LoadedBook {
        guard let rawText = try? String(contentsOf: url, encoding: .utf8) else {
            throw BookImportError.unreadableFile(url.path)
        }
        let defaultTitle = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        let manifest = buildManifestFromPlainText(title: existingEntry?.title ?? defaultTitle, text: rawText)
        guard !manifest.sentences.isEmpty else {
            throw BookImportError.emptyBook
        }

        var entry = existingEntry ?? BookEntry(
            title: manifest.title,
            textFilePath: url.path,
            hasAudioFiles: false
        )
        entry.textFilePath = url.path
        entry.hasAudioFiles = false
        entry.positionSentence = min(max(entry.positionSentence, 0), manifest.sentences.count - 1)
        entry.lastOpenedAt = Date()

        return LoadedBook(entry: entry, manifest: manifest, audioFolderURL: nil)
    }

    /// Converts plain text / markdown into a v1 Manifest with synthetic WPM timing (220 WPM baseline).
    public static func buildManifestFromPlainText(title: String, text: String, baselineWPM: Double = 220) -> Manifest {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let rawBlocks = normalized.components(separatedBy: "\n\n")

        var sentences: [ManifestSentence] = []
        var chapters: [ManifestChapter] = []
        var currentChapterTitle = "Chapter 1"
        var currentChapterStartSentence = 0
        var chapterCursorMs = 0.0
        var totalDurationMs = 0.0
        var charOffset = 0
        var paraIndex = 0
        let msPerWord = 60_000.0 / baselineWPM

        func finalizeChapterIfNeeded() {
            guard sentences.count > currentChapterStartSentence else { return }
            let chIdx = chapters.count
            chapters.append(ManifestChapter(
                index: chIdx,
                title: currentChapterTitle,
                file: String(format: "ch-%03d.mp3", chIdx),
                durationMs: chapterCursorMs,
                firstSentence: currentChapterStartSentence,
                lastSentence: sentences.count - 1
            ))
            totalDurationMs += chapterCursorMs
            chapterCursorMs = 0
            currentChapterStartSentence = sentences.count
        }

        for rawBlock in rawBlocks {
            let trimmed = rawBlock.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // Markdown heading starts a new chapter
            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " }).trimmingCharacters(in: .whitespaces)
                if !heading.isEmpty {
                    finalizeChapterIfNeeded()
                    currentChapterTitle = heading
                    continue
                }
            }

            let collapsed = trimmed.replacingOccurrences(of: "\n", with: " ")
            let split = splitIntoSentences(collapsed)
            let chapterIdx = chapters.count
            for sentenceText in split {
                let wordCount = max(1, sentenceText.split(whereSeparator: { $0.isWhitespace }).count)
                let duration = Double(wordCount) * msPerWord
                let startMs = chapterCursorMs
                let endMs = startMs + duration
                sentences.append(ManifestSentence(
                    i: sentences.count,
                    ch: chapterIdx,
                    startMs: startMs,
                    endMs: endMs,
                    charStart: charOffset,
                    page: nil,
                    text: sentenceText,
                    para: paraIndex
                ))
                chapterCursorMs = endMs + 180
                charOffset += sentenceText.count + 1
            }
            chapterCursorMs += PlaybackConstants.paragraphGapMs
            paraIndex += 1
        }

        finalizeChapterIfNeeded()

        return Manifest(
            version: 1,
            title: title,
            sourceFileType: "epub",
            voiceModel: "auto-reader",
            voice: "text",
            totalDurationMs: totalDurationMs,
            totalChars: charOffset,
            chapters: chapters,
            sentences: sentences
        )
    }

    public static func splitIntoSentences(_ paragraph: String) -> [String] {
        var results: [String] = []
        var buffer = ""
        let chars = Array(paragraph)
        for i in chars.indices {
            let c = chars[i]
            buffer.append(c)
            let isTerminal = (c == "." || c == "!" || c == "?")
            let nextIsSpaceOrEnd = (i + 1 == chars.count) || chars[i + 1].isWhitespace
            if isTerminal && nextIsSpaceOrEnd && buffer.count >= 12 {
                let clean = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { results.append(clean) }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { results.append(tail) }
        return results
    }

    /// Built-in sample book so the prototype works immediately on first launch.
    public static func demoBook() -> LoadedBook {
        let sampleText = """
        # Book IV — The Inner Citadel

        You have power over your mind—not outside events. Realize this, and you will find strength.

        The impediment to action advances action. What stands in the way becomes the way.

        Dwell on the beauty of life. Watch the stars, and see yourself running with them. Think constantly on the changes of the elements into each other, for such thoughts wash away the dust of earthly life.

        Waste no more time arguing about what a good person should be. Be one.

        # Book V — Morning Discipline

        At dawn, when you have trouble getting out of bed, tell yourself: I have to go to work—as a human being. What do I have to complain of, if I'm going to do what I was born for?

        Very little is needed to make a happy life; it is all within yourself, in your way of thinking.

        The soul becomes dyed with the color of its thoughts. Guard the quiet minutes between tasks, for they shape the whole of your day.
        """
        let manifest = buildManifestFromPlainText(title: "Meditations (Sample)", text: sampleText)
        let entry = BookEntry(
            title: "Meditations (Sample)",
            author: "Marcus Aurelius",
            hasAudioFiles: false,
            positionSentence: 0,
            playbackSpeed: 1.0,
            wpm: 240
        )
        return LoadedBook(entry: entry, manifest: manifest, audioFolderURL: nil)
    }
}
