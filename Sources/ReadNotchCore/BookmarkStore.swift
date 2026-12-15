import Foundation

public struct BookmarkRecord: Sendable, Equatable {
    public let bookTitle: String
    public let chapterTitle: String
    public let sentenceIndex: Int
    public let percent: Double
    public let text: String
    public let timestamp: Date

    public init(
        bookTitle: String,
        chapterTitle: String,
        sentenceIndex: Int,
        percent: Double,
        text: String,
        timestamp: Date = Date()
    ) {
        self.bookTitle = bookTitle
        self.chapterTitle = chapterTitle
        self.sentenceIndex = sentenceIndex
        self.percent = percent
        self.text = text
        self.timestamp = timestamp
    }
}

public enum BookmarkStore {
    public static var defaultMarkdownPath: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return docs.appendingPathComponent("NotchBook-Highlights.md").path
    }

    /// Formats a clean Markdown quote entry ready for Obsidian / Git / plain editors.
    public static func formatMarkdownEntry(_ record: BookmarkRecord) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let dateStr = formatter.string(from: record.timestamp)
        let pctStr = String(format: "%.1f%%", record.percent)
        let cleanText = record.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")

        return """
        > \(cleanText)
        > — **\(record.bookTitle)** · *\(record.chapterTitle)* · \(pctStr) · \(dateStr) <!-- s:\(record.sentenceIndex) -->

        """
    }

    /// Appends the bookmark to the target Markdown file, creating parent directories and header if needed.
    /// Returns `false` if this exact sentence from the same book was already the last saved entry.
    @discardableResult
    public static func append(_ record: BookmarkRecord, toPath path: String) throws -> Bool {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let dedupeMarker = "<!-- s:\(record.sentenceIndex) -->"
        if existing.contains(dedupeMarker) && existing.contains("**\(record.bookTitle)**") {
            // Check only the tail so re-reading later doesn't block forever, just prevents double-tap spam
            let tail = String(existing.suffix(600))
            if tail.contains(dedupeMarker) {
                return false
            }
        }

        let entry = formatMarkdownEntry(record)
        let header = existing.isEmpty ? "# NotchBook Highlights\n\n" : ""
        let separator = existing.isEmpty || existing.hasSuffix("\n\n") ? "" : (existing.hasSuffix("\n") ? "\n" : "\n\n")
        let nextContent = existing + header + separator + entry
        try nextContent.write(to: url, atomically: true, encoding: .utf8)
        return true
    }
}
