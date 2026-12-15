import Foundation
import ReadNotchCore

@main
@MainActor
struct ReadNotchSelfTest {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        if condition {
            print("  PASS: \(label)")
        } else {
            print("  FAIL: \(label)")
            failures += 1
        }
    }

    static func main() throws {
        print("Running ReadNotchCore verification suite...")

        // 1. Decode booksiveread v1 manifest.json
        let json = """
        {
          "version": 1,
          "title": "Dune",
          "sourceFileType": "epub",
          "voiceModel": "kokoro",
          "voice": "af_sky",
          "totalDurationMs": 120000,
          "totalChars": 400,
          "chapters": [
            {
              "index": 0,
              "title": "Chapter 1",
              "file": "ch-000.mp3",
              "durationMs": 120000,
              "firstSentence": 0,
              "lastSentence": 1
            }
          ],
          "sentences": [
            {
              "i": 0,
              "ch": 0,
              "startMs": 0,
              "endMs": 4000,
              "charStart": 0,
              "page": null,
              "text": "A beginning is the time for taking the most delicate care.",
              "para": 0
            },
            {
              "i": 1,
              "ch": 0,
              "startMs": 4200,
              "endMs": 8000,
              "charStart": 59,
              "page": null,
              "text": "That the balances are correct.",
              "para": 1
            }
          ]
        }
        """
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(json.utf8))
        check(manifest.title == "Dune" && manifest.sentences.count == 2, "Decodes booksiveread v1 manifest.json")

        // 2. Word splitting & readWordCount
        let words = ReadAlong.splitWords("Hello brave new world")
        let midProgress = ReadAlong.sentenceProgress(startMs: 1000, endMs: 3000, timeMs: 2000)
        check(words.count == 4 && midProgress == 0.5, "splitWords & sentenceProgress")
        check(ReadAlong.readWordCount(words: words, progress: midProgress) == 2, "readWordCount at 50%")
        check(ReadAlong.readWordCount(words: words, progress: 1.0) == 4, "readWordCount at 100%")

        // 3. Paragraph layout with 700ms gap fallback
        let s0 = ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 1000, charStart: 0, text: "First.")
        let s1 = ManifestSentence(i: 1, ch: 0, startMs: 1200, endMs: 2200, charStart: 7, text: "Same para.")
        let s2 = ManifestSentence(i: 2, ch: 0, startMs: 3100, endMs: 4000, charStart: 18, text: "New para after 900ms gap.")
        let gapManifest = Manifest(
            title: "GapTest",
            totalDurationMs: 4000,
            totalChars: 43,
            chapters: [ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 4000, firstSentence: 0, lastSentence: 2)],
            sentences: [s0, s1, s2]
        )
        let layout = ReadAlong.buildParagraphLayout(manifest: gapManifest)
        check(layout.paragraphs.count == 2 && layout.paragraphOfSentence == [0, 0, 1], "buildParagraphLayout 700ms gap rule")

        // 4. sentenceAtChapterTime 1ms tolerance
        let tolManifest = Manifest(
            title: "Tol",
            totalDurationMs: 138000,
            totalChars: 9,
            chapters: [ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 138000, firstSentence: 0, lastSentence: 1)],
            sentences: [
                ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 1000, charStart: 0, text: "One."),
                ManifestSentence(i: 1, ch: 0, startMs: 134075, endMs: 138000, charStart: 5, text: "Two.")
            ]
        )
        check(ReadAlong.sentenceAtChapterTime(manifest: tolManifest, chapterIndex: 0, timeMs: 134074.5) == 1, "sentenceAtChapterTime 1ms tolerance")

        // 5. BookProgress calculation
        let ch0 = ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 600_000, firstSentence: 0, lastSentence: 0)
        let ch1 = ManifestChapter(index: 1, title: "Ch 2", file: "ch-001.mp3", durationMs: 600_000, firstSentence: 1, lastSentence: 1)
        let progManifest = Manifest(
            title: "Prog",
            totalDurationMs: 1_200_000,
            totalChars: 20,
            chapters: [ch0, ch1],
            sentences: [
                ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 600_000, charStart: 0, text: "A"),
                ManifestSentence(i: 1, ch: 1, startMs: 0, endMs: 600_000, charStart: 2, text: "B")
            ]
        )
        let progress = BookProgressCalculator.compute(manifest: progManifest, chapterIndex: 1, currentTimeMs: 300_000, playbackRate: 1.5)
        check(progress.percent == 75.0 && BookProgressCalculator.formatDuration(ms: progress.remainingAtRateMs) == "3m", "BookProgressCalculator & formatDuration")

        // 6. Plain-text / Markdown import & demoBook
        let md = "# Intro\n\nHello world from ReadNotch. This is sentence two!\n\n# Chapter Two\n\nReading between AI agent runs beats scrolling social feeds."
        let mdManifest = BookLoader.buildManifestFromPlainText(title: "Sample", text: md)
        check(mdManifest.chapters.count == 2 && mdManifest.sentences.count == 3, "Plain-text/Markdown book import")
        check(!BookLoader.demoBook().manifest.sentences.isEmpty, "Built-in demo book ready")

        // 7. Rolling 2-line word window for long sentences
        let longText = Array(repeating: "challenger", count: 30).joined(separator: " ")
        let longWords = ReadAlong.splitWords(longText)
        let wStart = ReadAlong.visibleWordWindow(words: longWords, activeWordCount: 2, maxCharsPerWindow: 80)
        let wMid = ReadAlong.visibleWordWindow(words: longWords, activeWordCount: 15, maxCharsPerWindow: 80)
        check(!wStart.hasPrefix && wStart.hasSuffix, "Rolling window starts without prefix ellipsis")
        check(wMid.hasPrefix && wMid.hasSuffix && wMid.localLitCount > 0, "Rolling window tracks active word mid-sentence")

        // 8. Markdown bookmark appending & deduplication
        let tmpBookmark = "/tmp/readnotch-selftest-highlights.md"
        try? FileManager.default.removeItem(atPath: tmpBookmark)
        let rec = BookmarkRecord(
            bookTitle: "The Challenger Sale",
            chapterTitle: "Chapter 2",
            sentenceIndex: 42,
            percent: 18.4,
            text: "Teaching for differentiation drives commercial insight."
        )
        let firstSave = try BookmarkStore.append(rec, toPath: tmpBookmark)
        let dupSave = try BookmarkStore.append(rec, toPath: tmpBookmark)
        let mdSaved = try String(contentsOfFile: tmpBookmark, encoding: .utf8)
        check(firstSave && !dupSave && mdSaved.contains("The Challenger Sale") && mdSaved.contains("18.4%"), "BookmarkStore saves & deduplicates Markdown")
        try? FileManager.default.removeItem(atPath: tmpBookmark)

        if failures > 0 {
            print("FAILED: \(failures) assertion(s)")
            exit(1)
        }
        print("ALL CHECKS PASSED")
    }
}
