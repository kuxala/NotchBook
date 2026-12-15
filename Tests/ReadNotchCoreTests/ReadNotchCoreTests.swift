import Foundation
import Testing
@testable import ReadNotchCore

@Suite("ReadNotchCore Tests")
struct ReadNotchCoreTests {

    @Test("Decodes booksiveread v1 manifest.json format")
    func decodesManifestV1() throws {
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
        #expect(manifest.title == "Dune")
        #expect(manifest.chapters.count == 1)
        #expect(manifest.sentences.count == 2)
        #expect(manifest.sentences[1].para == 1)
    }

    @Test("Splits words and computes readWordCount cleanly")
    func wordHighlightingProgress() {
        let text = "Hello brave new world"
        let words = ReadAlong.splitWords(text)
        #expect(words.count == 4)
        #expect(words[0].text == "Hello")
        #expect(words[0].startFraction == 0.0)
        #expect(words[3].text == "world")

        let midProgress = ReadAlong.sentenceProgress(startMs: 1000, endMs: 3000, timeMs: 2000)
        #expect(midProgress == 0.5)
        let countAtMid = ReadAlong.readWordCount(words: words, progress: midProgress)
        #expect(countAtMid == 2)

        let countAtEnd = ReadAlong.readWordCount(words: words, progress: 1.0)
        #expect(countAtEnd == 4)
    }

    @Test("Paragraph layout respects para field and 700ms gap fallback")
    func paragraphLayoutRules() {
        let s0 = ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 1000, charStart: 0, text: "First.")
        let s1 = ManifestSentence(i: 1, ch: 0, startMs: 1200, endMs: 2200, charStart: 7, text: "Same para.")
        let s2 = ManifestSentence(i: 2, ch: 0, startMs: 3100, endMs: 4000, charStart: 18, text: "New para after 900ms gap.")
        let manifest = Manifest(
            title: "Test",
            totalDurationMs: 4000,
            totalChars: 43,
            chapters: [ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 4000, firstSentence: 0, lastSentence: 2)],
            sentences: [s0, s1, s2]
        )

        let layout = ReadAlong.buildParagraphLayout(manifest: manifest)
        #expect(layout.paragraphs.count == 2)
        #expect(layout.paragraphOfSentence == [0, 0, 1])
    }

    @Test("Binary search sentenceAtChapterTime handles 1ms float tolerance")
    func sentenceLookupTolerance() {
        let s0 = ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 1000, charStart: 0, text: "One.")
        let s1 = ManifestSentence(i: 1, ch: 0, startMs: 134075, endMs: 138000, charStart: 5, text: "Two.")
        let manifest = Manifest(
            title: "Test",
            totalDurationMs: 138000,
            totalChars: 9,
            chapters: [ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 138000, firstSentence: 0, lastSentence: 1)],
            sentences: [s0, s1]
        )

        #expect(ReadAlong.sentenceAtChapterTime(manifest: manifest, chapterIndex: 0, timeMs: 134074.5) == 1)
        #expect(ReadAlong.sentenceAtChapterTime(manifest: manifest, chapterIndex: 0, timeMs: 500) == 0)
    }

    @Test("Computes book progress and formats remaining duration")
    func bookProgressCalculation() {
        let ch0 = ManifestChapter(index: 0, title: "Ch 1", file: "ch-000.mp3", durationMs: 600_000, firstSentence: 0, lastSentence: 0)
        let ch1 = ManifestChapter(index: 1, title: "Ch 2", file: "ch-001.mp3", durationMs: 600_000, firstSentence: 1, lastSentence: 1)
        let manifest = Manifest(
            title: "Test",
            totalDurationMs: 1_200_000,
            totalChars: 20,
            chapters: [ch0, ch1],
            sentences: [
                ManifestSentence(i: 0, ch: 0, startMs: 0, endMs: 600_000, charStart: 0, text: "A"),
                ManifestSentence(i: 1, ch: 1, startMs: 0, endMs: 600_000, charStart: 2, text: "B")
            ]
        )

        let progress = BookProgressCalculator.compute(
            manifest: manifest,
            chapterIndex: 1,
            currentTimeMs: 300_000,
            playbackRate: 1.5
        )
        #expect(progress.percent == 75.0)
        #expect(progress.chapterNumber == 2)
        #expect(progress.chapterCount == 2)
        #expect(BookProgressCalculator.formatDuration(ms: progress.remainingAtRateMs) == "3m")
    }

    @Test("Builds playable manifest from plain Markdown text")
    func plainTextImport() {
        let md = """
        # Intro

        Hello world from ReadNotch. This is the second sentence!

        # Chapter Two

        Reading between AI agent runs beats scrolling social feeds.
        """
        let manifest = BookLoader.buildManifestFromPlainText(title: "Sample", text: md)
        #expect(manifest.chapters.count == 2)
        #expect(manifest.chapters[0].title == "Intro")
        #expect(manifest.chapters[1].title == "Chapter Two")
        #expect(manifest.sentences.count == 3)
        #expect(manifest.totalDurationMs > 0)
    }
}
