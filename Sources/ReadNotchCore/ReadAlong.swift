import Foundation

// MARK: - Ported from booksiveread src/lib/readAlong.ts & src/lib/paperPageMapping.ts

public struct Paragraph: Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let firstSentence: Int
    public let lastSentence: Int

    public init(index: Int, firstSentence: Int, lastSentence: Int) {
        self.index = index
        self.firstSentence = firstSentence
        self.lastSentence = lastSentence
    }
}

public struct ParagraphLayout: Sendable, Equatable {
    public let paragraphs: [Paragraph]
    /// sentence index -> paragraph index
    public let paragraphOfSentence: [Int]

    public init(paragraphs: [Paragraph], paragraphOfSentence: [Int]) {
        self.paragraphs = paragraphs
        self.paragraphOfSentence = paragraphOfSentence
    }
}

public struct WordSpan: Sendable, Equatable, Identifiable {
    public let id: Int
    public let text: String
    /// Fraction (0..1) of the sentence's characters before this word starts
    public let startFraction: Double

    public init(id: Int, text: String, startFraction: Double) {
        self.id = id
        self.text = text
        self.startFraction = startFraction
    }
}

public enum ReadAlong {
    private static func startsNewParagraph(manifest: Manifest, index: Int) -> Bool {
        if index == 0 { return true }
        let sentence = manifest.sentences[index]
        let previous = manifest.sentences[index - 1]
        if let para = sentence.para, let prevPara = previous.para {
            return para != prevPara
        }
        if sentence.ch != previous.ch { return true }
        return sentence.startMs - previous.endMs >= PlaybackConstants.paragraphGapMs
    }

    /// Uses `sentences[].para` when present, otherwise the 700ms gap rule. Computed once per manifest.
    public static func buildParagraphLayout(manifest: Manifest) -> ParagraphLayout {
        var paragraphs: [Paragraph] = []
        var paragraphOfSentence: [Int] = []
        paragraphOfSentence.reserveCapacity(manifest.sentences.count)

        for index in manifest.sentences.indices {
            if startsNewParagraph(manifest: manifest, index: index) {
                paragraphs.append(Paragraph(index: paragraphs.count, firstSentence: index, lastSentence: index))
            }
            let lastIdx = paragraphs.count - 1
            let current = paragraphs[lastIdx]
            paragraphs[lastIdx] = Paragraph(
                index: current.index,
                firstSentence: current.firstSentence,
                lastSentence: index
            )
            paragraphOfSentence.append(current.index)
        }
        return ParagraphLayout(paragraphs: paragraphs, paragraphOfSentence: paragraphOfSentence)
    }

    /// Splits a sentence into words with estimated start position by character proportion.
    public static func splitWords(_ text: String) -> [WordSpan] {
        var words: [WordSpan] = []
        let utf16 = text.utf16
        let total = Double(max(utf16.count, 1))

        var idx = text.startIndex
        var wordId = 0
        while idx < text.endIndex {
            while idx < text.endIndex && text[idx].isWhitespace {
                idx = text.index(after: idx)
            }
            guard idx < text.endIndex else { break }
            let wordStart = idx
            while idx < text.endIndex && !text[idx].isWhitespace {
                idx = text.index(after: idx)
            }
            let charOffset = text.utf16.distance(from: text.startIndex, to: wordStart)
            let wordText = String(text[wordStart..<idx])
            words.append(WordSpan(id: wordId, text: wordText, startFraction: Double(charOffset) / total))
            wordId += 1
        }
        return words
    }

    /// 0..1 progress through the sentence audio.
    public static func sentenceProgress(startMs: Double, endMs: Double, timeMs: Double) -> Double {
        let span = endMs - startMs
        if span <= 0 { return 1 }
        return min(1, max(0, (timeMs - startMs) / span))
    }

    /// Number of words already "read" at a given progress (a word counts once its start is reached).
    public static func readWordCount(words: [WordSpan], progress: Double) -> Int {
        var count = 0
        while count < words.count && words[count].startFraction <= progress {
            count += 1
        }
        return count
    }

    /// Last sentence in a chapter file with startMs <= timeMs + 1ms (binary search).
    public static func sentenceAtChapterTime(manifest: Manifest, chapterIndex: Int, timeMs: Double) -> Int {
        guard chapterIndex >= 0, chapterIndex < manifest.chapters.count, !manifest.sentences.isEmpty else {
            return 0
        }
        let chapter = manifest.chapters[chapterIndex]
        var low = max(0, chapter.firstSentence)
        var high = min(manifest.sentences.count - 1, chapter.lastSentence)
        var found = low
        while low <= high {
            let mid = (low + high) / 2
            if manifest.sentences[mid].startMs <= timeMs + 1 {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }

    /// Interval in seconds per word for WPM auto-reading, with a slight pause on punctuation.
    public static func wordIntervalSeconds(word: String, wpm: Int) -> Double {
        let clampedWPM = Double(min(max(wpm, PlaybackConstants.minWPM), PlaybackConstants.maxWPM))
        let base = 60.0 / clampedWPM
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return base }
        if ".!?".contains(last) {
            return base * 1.65
        } else if ",;:—–".contains(last) {
            return base * 1.25
        } else if trimmed.count >= 10 {
            return base * 1.15
        }
        return base
    }

    /// Slices a long sentence into a clean 2-line rolling window (paged in chunks) around the active word
    /// so long PDF sentences never clip out of view in the compact Liquid Glass card.
    public static func visibleWordWindow(
        words: [WordSpan],
        activeWordCount: Int,
        maxCharsPerWindow: Int = 112
    ) -> (slice: ArraySlice<WordSpan>, localLitCount: Int, hasPrefix: Bool, hasSuffix: Bool) {
        guard !words.isEmpty else { return ([][...], 0, false, false) }

        // Partition words into clean page chunks of ~maxCharsPerWindow characters
        var chunks: [Range<Int>] = []
        var chunkStart = 0
        var charCount = 0
        for idx in words.indices {
            let wordLen = words[idx].text.count + (idx > chunkStart ? 1 : 0)
            if idx > chunkStart && charCount + wordLen > maxCharsPerWindow {
                chunks.append(chunkStart..<idx)
                chunkStart = idx
                charCount = words[idx].text.count
            } else {
                charCount += wordLen
            }
        }
        if chunkStart < words.count {
            chunks.append(chunkStart..<words.count)
        }

        let focusIdx = min(max(activeWordCount - 1, 0), words.count - 1)
        let activeChunk = chunks.first(where: { $0.contains(focusIdx) }) ?? (0..<words.count)
        let localLit = min(max(activeWordCount - activeChunk.lowerBound, 0), activeChunk.count)
        return (
            slice: words[activeChunk],
            localLitCount: localLit,
            hasPrefix: activeChunk.lowerBound > 0,
            hasSuffix: activeChunk.upperBound < words.count
        )
    }
}
