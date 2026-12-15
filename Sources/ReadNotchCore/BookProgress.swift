import Foundation

// MARK: - Ported from booksiveread src/lib/bookProgress.ts

public struct BookProgress: Sendable, Equatable {
    public let elapsedMs: Double
    public let totalMs: Double
    /// 0-100, one decimal
    public let percent: Double
    public let remainingMs: Double
    public let remainingAtRateMs: Double
    /// 1-based
    public let chapterNumber: Int
    public let chapterCount: Int

    public init(
        elapsedMs: Double,
        totalMs: Double,
        percent: Double,
        remainingMs: Double,
        remainingAtRateMs: Double,
        chapterNumber: Int,
        chapterCount: Int
    ) {
        self.elapsedMs = elapsedMs
        self.totalMs = totalMs
        self.percent = percent
        self.remainingMs = remainingMs
        self.remainingAtRateMs = remainingAtRateMs
        self.chapterNumber = chapterNumber
        self.chapterCount = chapterCount
    }
}

public enum BookProgressCalculator {
    public static func compute(
        manifest: Manifest,
        chapterIndex: Int,
        currentTimeMs: Double,
        playbackRate: Double
    ) -> BookProgress {
        let chapters = manifest.chapters
        let chapterSumMs = chapters.reduce(0.0) { $0 + $1.durationMs }
        let totalMs = manifest.totalDurationMs > 0 ? manifest.totalDurationMs : chapterSumMs
        let clampedChapter = max(0, min(chapterIndex, max(chapters.count - 1, 0)))
        let previousMs = chapters.prefix(clampedChapter).reduce(0.0) { $0 + $1.durationMs }
        let elapsedMs = min(previousMs + max(currentTimeMs, 0), totalMs)
        let remainingMs = max(totalMs - elapsedMs, 0)
        let rate = playbackRate > 0 ? playbackRate : 1.0
        let percent = totalMs > 0 ? (elapsedMs / totalMs * 1000).rounded() / 10 : 0
        return BookProgress(
            elapsedMs: elapsedMs,
            totalMs: totalMs,
            percent: percent,
            remainingMs: remainingMs,
            remainingAtRateMs: remainingMs / rate,
            chapterNumber: min(clampedChapter + 1, chapters.count),
            chapterCount: chapters.count
        )
    }

    public static func formatDuration(ms: Double) -> String {
        let totalMinutes = max(Int((ms / 60_000.0).rounded()), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
