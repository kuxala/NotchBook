import AVFoundation
import AppKit
import Foundation
import Observation
import ReadNotchCore

@MainActor
@Observable
final class PlaybackEngine: NSObject, AVAudioPlayerDelegate {
    // MARK: - Library & Active Book
    private let store: LibraryStore
    var books: [BookEntry] = []
    var loadedBook: LoadedBook
    var preferences: AppPreferences
    var lastImportError: String?

    // MARK: - Reading State
    var readingMode: ReadingMode = .autoRead
    var isPlaying: Bool = false
    var sentenceIndex: Int = 0
    var chapterIndex: Int = 0
    var currentTimeMs: Double = 0
    var speed: Double = 1.0
    var wpm: Int = PlaybackConstants.defaultWPM
    /// Number of words currently highlighted in the active sentence (drives ReadAlong & Auto-Reader)
    var highlightedWordCount: Int = 0

    // MARK: - Notch & Agent State
    var isExpanded: Bool = true
    var isHovered: Bool = false
    var isPinned: Bool = false
    var isAgentRunning: Bool = false
    var agentName: String = "Agent"
    var agentStartedAt: Date?
    var agentElapsedText: String = "0m 00s"
    var agentJustFinished: Bool = false
    var justBookmarked: Bool = false
    var bookmarkFeedbackText: String = "Saved"

    // MARK: - Active Display Hardware Notch Metrics
    var isOnPhysicalNotchScreen: Bool = false
    var physicalNotchWidth: CGFloat = 190
    var physicalNotchHeight: CGFloat = 34

    // MARK: - Private Timers & Audio
    private var audioPlayer: AVAudioPlayer?
    private var loadedAudioChapterIndex: Int = -1
    private var audioTicker: Timer?
    private var autoReadTask: Task<Void, Never>?
    private var coverFetchTask: Task<Void, Never>?
    private var agentTimer: Timer?
    private var agentDoneDismissTask: Task<Void, Never>?
    private var bookmarkFlashTask: Task<Void, Never>?
    private var lastSaveTime: Date = .distantPast

    var resolvedCoverImage: NSImage?

    var onNotchLayoutChanged: (() -> Void)?

    // MARK: - Computed Helpers

    var manifest: Manifest { loadedBook.manifest }
    var layout: ParagraphLayout { loadedBook.layout }

    var currentSentence: ManifestSentence? {
        guard sentenceIndex >= 0, sentenceIndex < manifest.sentences.count else { return nil }
        return manifest.sentences[sentenceIndex]
    }

    var currentChapter: ManifestChapter? {
        guard chapterIndex >= 0, chapterIndex < manifest.chapters.count else { return nil }
        return manifest.chapters[chapterIndex]
    }

    var currentWords: [WordSpan] {
        guard let sentence = currentSentence else { return [] }
        return ReadAlong.splitWords(sentence.text)
    }

    var bookProgress: BookProgress {
        let effectiveRate: Double = readingMode == .autoRead
            ? Double(wpm) / 220.0
            : speed
        return BookProgressCalculator.compute(
            manifest: manifest,
            chapterIndex: chapterIndex,
            currentTimeMs: currentTimeMs,
            playbackRate: effectiveRate
        )
    }

    var hasAudio: Bool {
        loadedBook.audioFolderURL != nil
    }

    var coverImage: NSImage? {
        if let resolved = resolvedCoverImage {
            return resolved
        }
        guard let path = loadedBook.entry.coverImagePath else { return nil }
        return NSImage(contentsOfFile: path)
    }

    // MARK: - Init

    init(store: LibraryStore = LibraryStore()) {
        self.store = store
        let persisted = store.load()
        self.preferences = persisted.preferences
        self.books = persisted.books
        self.readingMode = persisted.readingMode

        var initialBook = BookLoader.demoBook()
        if let activeId = persisted.activeBookId,
           let entry = persisted.books.first(where: { $0.id == activeId }),
           let restored = Self.restoreBook(entry: entry) {
            initialBook = restored
        } else if let first = persisted.books.first,
                  let restored = Self.restoreBook(entry: first) {
            initialBook = restored
        }

        self.loadedBook = initialBook
        super.init()

        self.speed = initialBook.entry.playbackSpeed
        self.wpm = initialBook.entry.wpm
        // Never attempt audio playback without real MP3 files
        if initialBook.audioFolderURL == nil {
            self.readingMode = .autoRead
        }
        applyInitialSentence(initialBook.entry.positionSentence)
        refreshCoverImage()
    }

    private static func restoreBook(entry: BookEntry) -> LoadedBook? {
        if let folder = entry.folderPath {
            return try? BookLoader.loadAudiobookFolder(at: URL(fileURLWithPath: folder), existingEntry: entry)
        }
        if let textPath = entry.textFilePath {
            return try? BookLoader.loadTextFile(at: URL(fileURLWithPath: textPath), existingEntry: entry)
        }
        return nil
    }

    private func applyInitialSentence(_ target: Int) {
        guard !manifest.sentences.isEmpty else { return }
        let clamped = min(max(target, 0), manifest.sentences.count - 1)
        let sentence = manifest.sentences[clamped]
        sentenceIndex = clamped
        chapterIndex = sentence.ch
        currentTimeMs = sentence.startMs
        highlightedWordCount = 0
        loadedAudioChapterIndex = -1
    }

    // MARK: - Import & Library

    func importAudiobookFolder(url: URL) {
        lastImportError = nil
        do {
            let existing = books.first {
                $0.folderPath == url.path || $0.folderPath == url.deletingLastPathComponent().path
            }
            let loaded = try BookLoader.loadAudiobookFolder(at: url, existingEntry: existing)
            activate(loaded: loaded)
        } catch {
            lastImportError = error.localizedDescription
        }
    }

    func importTextFile(url: URL) {
        lastImportError = nil
        do {
            let existing = books.first { $0.textFilePath == url.path }
            let loaded = try BookLoader.loadTextFile(at: url, existingEntry: existing)
            activate(loaded: loaded)
        } catch {
            lastImportError = error.localizedDescription
        }
    }

    func importDroppedURL(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue || url.lastPathComponent == "manifest.json" {
            importAudiobookFolder(url: url)
        } else if ["txt", "md", "markdown"].contains(url.pathExtension.lowercased()) {
            importTextFile(url: url)
        } else if ["jpg", "jpeg", "png", "webp"].contains(url.pathExtension.lowercased()) {
            setCustomCover(url: url)
        }
    }

    func setCustomCover(url: URL) {
        var updated = loadedBook.entry
        updated.coverImagePath = url.path
        loadedBook = LoadedBook(entry: updated, manifest: loadedBook.manifest, audioFolderURL: loadedBook.audioFolderURL)
        resolvedCoverImage = NSImage(contentsOfFile: url.path)
        upsertBook(updated)
        persistState()
    }

    func refreshCoverImage() {
        coverFetchTask?.cancel()
        if let path = loadedBook.entry.coverImagePath,
           let img = NSImage(contentsOfFile: path) {
            resolvedCoverImage = img
            return
        }
        resolvedCoverImage = nil

        let bookId = loadedBook.entry.id
        let title = manifest.title
        let author = loadedBook.entry.author
        let firstAudio = manifest.chapters.first.flatMap { loadedBook.audioURL(for: $0) }

        coverFetchTask = Task { [weak self] in
            guard let localPath = await CoverFetcher.resolveCoverPath(
                title: title,
                author: author,
                firstAudioURL: firstAudio
            ) else { return }
            await MainActor.run { [weak self] in
                guard let self, self.loadedBook.entry.id == bookId else { return }
                var updated = self.loadedBook.entry
                updated.coverImagePath = localPath
                self.loadedBook = LoadedBook(
                    entry: updated,
                    manifest: self.loadedBook.manifest,
                    audioFolderURL: self.loadedBook.audioFolderURL
                )
                self.resolvedCoverImage = NSImage(contentsOfFile: localPath)
                if updated.folderPath != nil || updated.textFilePath != nil {
                    self.upsertBook(updated)
                    self.persistState()
                }
            }
        }
    }

    func selectBook(_ entry: BookEntry) {
        pause()
        if let restored = Self.restoreBook(entry: entry) {
            activate(loaded: restored)
        }
    }

    func loadDemoBook() {
        pause()
        let demo = BookLoader.demoBook()
        loadedBook = demo
        readingMode = .autoRead
        speed = 1.0
        wpm = preferences.defaultWPM
        applyInitialSentence(0)
        refreshCoverImage()
        persistState()
    }

    private func activate(loaded: LoadedBook) {
        pause()
        audioPlayer?.stop()
        audioPlayer = nil
        loadedAudioChapterIndex = -1

        loadedBook = loaded
        speed = loaded.entry.playbackSpeed
        wpm = loaded.entry.wpm
        readingMode = loaded.audioFolderURL != nil ? .audio : .autoRead
        applyInitialSentence(loaded.entry.positionSentence)
        refreshCoverImage()
        upsertBook(loaded.entry)
        persistState()
        isExpanded = true
        onNotchLayoutChanged?()
    }

    private func upsertBook(_ entry: BookEntry) {
        if let idx = books.firstIndex(where: { $0.id == entry.id }) {
            books[idx] = entry
        } else {
            books.insert(entry, at: 0)
        }
    }

    func persistState() {
        var currentEntry = loadedBook.entry
        currentEntry.positionSentence = sentenceIndex
        currentEntry.playbackSpeed = speed
        currentEntry.wpm = wpm
        currentEntry.lastOpenedAt = Date()
        if currentEntry.folderPath != nil || currentEntry.textFilePath != nil {
            upsertBook(currentEntry)
        }
        let state = PersistedState(
            books: books,
            activeBookId: currentEntry.id,
            readingMode: readingMode,
            preferences: preferences
        )
        store.save(state)
    }

    // MARK: - Reading Mode Switching

    func setReadingMode(_ mode: ReadingMode) {
        let wasPlaying = isPlaying
        let resolved: ReadingMode = hasAudio ? mode : .autoRead
        pause()
        readingMode = resolved
        if resolved == .silent {
            audioPlayer?.volume = 0
        } else if resolved == .audio {
            audioPlayer?.volume = 1
        }
        persistState()
        if wasPlaying {
            play()
        }
    }

    func cycleReadingMode() {
        guard hasAudio else {
            readingMode = .autoRead
            return
        }
        switch readingMode {
        case .audio: setReadingMode(.silent)
        case .silent: setReadingMode(.autoRead)
        case .autoRead: setReadingMode(.audio)
        }
    }

    // MARK: - Playback Controls (Real Audiobook MP3 + Silent Read-Along + Visual WPM Auto-Reader)

    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        guard !manifest.sentences.isEmpty else { return }
        if readingMode == .autoRead || !hasAudio {
            readingMode = .autoRead
            startAutoReader()
        } else {
            startAudioPlayback()
        }
    }

    func pause() {
        isPlaying = false
        stopAutoReader()
        stopAudioTicker()
        audioPlayer?.pause()
        persistState()
    }

    func setSpeed(_ nextSpeed: Double) {
        speed = nextSpeed
        audioPlayer?.rate = Float(nextSpeed)
        persistState()
    }

    func cycleSpeed() {
        let speeds = PlaybackConstants.speeds
        if let idx = speeds.firstIndex(where: { abs($0 - speed) < 0.01 }) {
            setSpeed(speeds[(idx + 1) % speeds.count])
        } else {
            setSpeed(1.0)
        }
    }

    func cycleSpeedOrWPM() {
        if readingMode == .autoRead {
            let steps = [180, 220, 260, 300, 360]
            if let idx = steps.firstIndex(where: { $0 > wpm }) {
                wpm = steps[idx]
            } else {
                wpm = steps[0]
            }
            preferences.defaultWPM = wpm
            persistState()
        } else {
            cycleSpeed()
        }
    }

    func adjustWPM(delta: Int) {
        wpm = min(max(wpm + delta, PlaybackConstants.minWPM), PlaybackConstants.maxWPM)
        preferences.defaultWPM = wpm
        persistState()
    }

    func seekToSentence(_ target: Int) {
        guard !manifest.sentences.isEmpty else { return }
        let clamped = min(max(target, 0), manifest.sentences.count - 1)
        let sentence = manifest.sentences[clamped]
        let wasPlaying = isPlaying

        stopAutoReader()
        sentenceIndex = clamped
        chapterIndex = sentence.ch
        currentTimeMs = sentence.startMs
        highlightedWordCount = 0

        if wasPlaying {
            play()
        } else if hasAudio && readingMode != .autoRead {
            loadChapterAudioIfNeeded(chapterIndex: sentence.ch, seekMs: sentence.startMs, autoplay: false)
        }
        persistState()
    }

    func seekToChapter(_ targetChapter: Int) {
        guard targetChapter >= 0, targetChapter < manifest.chapters.count else { return }
        seekToSentence(manifest.chapters[targetChapter].firstSentence)
    }

    func previousSentence() {
        if let current = currentSentence,
           hasAudio && readingMode != .autoRead,
           currentTimeMs - current.startMs > 1500,
           current.ch == chapterIndex {
            seekToSentence(sentenceIndex)
            return
        }
        seekToSentence(sentenceIndex - 1)
    }

    func nextSentence() {
        seekToSentence(sentenceIndex + 1)
    }

    func skipBy(seconds: Double) {
        if readingMode == .autoRead || !hasAudio {
            let deltaSentences = seconds > 0 ? 2 : -2
            seekToSentence(sentenceIndex + deltaSentences)
            return
        }
        let targetMs = currentTimeMs + seconds * 1000.0
        guard let chapter = currentChapter else { return }
        let wasPlaying = isPlaying
        if targetMs < 0 && chapterIndex > 0 {
            let prev = manifest.chapters[chapterIndex - 1]
            loadChapterAudioIfNeeded(chapterIndex: prev.index, seekMs: max(prev.durationMs + targetMs, 0), autoplay: wasPlaying)
        } else if targetMs > chapter.durationMs && chapterIndex < manifest.chapters.count - 1 {
            loadChapterAudioIfNeeded(chapterIndex: chapterIndex + 1, seekMs: targetMs - chapter.durationMs, autoplay: wasPlaying)
        } else {
            let clampedMs = max(0, targetMs)
            currentTimeMs = clampedMs
            audioPlayer?.currentTime = clampedMs / 1000.0
            syncSentenceFromAudioTime(clampedMs)
        }
    }

    // MARK: - Real Audiobook MP3 Engine

    private func startAudioPlayback() {
        stopAutoReader()
        loadChapterAudioIfNeeded(chapterIndex: chapterIndex, seekMs: currentTimeMs, autoplay: true)
    }

    private func loadChapterAudioIfNeeded(chapterIndex nextChapter: Int, seekMs: Double, autoplay: Bool) {
        guard nextChapter >= 0, nextChapter < manifest.chapters.count else { return }
        let chapter = manifest.chapters[nextChapter]

        if loadedAudioChapterIndex == nextChapter, let player = audioPlayer {
            player.currentTime = max(0, seekMs / 1000.0)
            player.rate = Float(speed)
            player.volume = readingMode == .silent ? 0 : 1
            currentTimeMs = seekMs
            syncSentenceFromAudioTime(seekMs)
            if autoplay {
                player.play()
                isPlaying = true
                startAudioTicker()
            }
            return
        }

        guard let url = loadedBook.audioURL(for: chapter) else {
            lastImportError = "Missing \(chapter.file) in folder — switched to silent Auto-Read"
            readingMode = .autoRead
            if autoplay { startAutoReader() }
            return
        }

        do {
            audioPlayer?.stop()
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.enableRate = true
            player.rate = Float(speed)
            player.volume = readingMode == .silent ? 0 : 1
            player.prepareToPlay()
            player.currentTime = max(0, seekMs / 1000.0)

            audioPlayer = player
            loadedAudioChapterIndex = nextChapter
            chapterIndex = nextChapter
            currentTimeMs = seekMs
            syncSentenceFromAudioTime(seekMs)

            if autoplay {
                player.play()
                isPlaying = true
                startAudioTicker()
            }
        } catch {
            lastImportError = "Audio load failed: \(error.localizedDescription)"
            readingMode = .autoRead
            if autoplay { startAutoReader() }
        }
    }

    private func startAudioTicker() {
        stopAudioTicker()
        audioTicker = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickAudio()
            }
        }
    }

    private func stopAudioTicker() {
        audioTicker?.invalidate()
        audioTicker = nil
    }

    private func tickAudio() {
        guard let player = audioPlayer, player.isPlaying else { return }
        let ms = player.currentTime * 1000.0
        currentTimeMs = ms
        syncSentenceFromAudioTime(ms)

        if Date().timeIntervalSince(lastSaveTime) > 15 {
            lastSaveTime = Date()
            persistState()
        }
    }

    private func syncSentenceFromAudioTime(_ timeMs: Double) {
        let nextIdx = ReadAlong.sentenceAtChapterTime(
            manifest: manifest,
            chapterIndex: chapterIndex,
            timeMs: timeMs
        )
        if nextIdx != sentenceIndex {
            sentenceIndex = nextIdx
        }
        guard let sentence = currentSentence else { return }
        let words = ReadAlong.splitWords(sentence.text)
        let progress = ReadAlong.sentenceProgress(startMs: sentence.startMs, endMs: sentence.endMs, timeMs: timeMs)
        highlightedWordCount = ReadAlong.readWordCount(words: words, progress: progress)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            let nextChapter = self.chapterIndex + 1
            if flag && nextChapter < self.manifest.chapters.count {
                self.persistState()
                self.loadChapterAudioIfNeeded(chapterIndex: nextChapter, seekMs: 0, autoplay: true)
            } else {
                self.isPlaying = false
                self.stopAudioTicker()
                self.persistState()
            }
        }
    }

    // MARK: - Standalone Silent Visual WPM Auto-Reader

    private func startAutoReader() {
        stopAudioTicker()
        audioPlayer?.pause()
        stopAutoReader()
        isPlaying = true

        autoReadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isPlaying {
                guard let sentence = self.currentSentence else {
                    self.isPlaying = false
                    break
                }
                let words = ReadAlong.splitWords(sentence.text)
                if words.isEmpty {
                    if !self.advanceSentenceCursor() { break }
                    continue
                }

                let startWord = min(self.highlightedWordCount, words.count)
                for wordIdx in startWord..<words.count {
                    if Task.isCancelled || !self.isPlaying { return }
                    self.highlightedWordCount = wordIdx + 1
                    let frac = Double(wordIdx + 1) / Double(max(words.count, 1))
                    self.currentTimeMs = sentence.startMs + frac * max(sentence.endMs - sentence.startMs, 1)

                    let waitSeconds = ReadAlong.wordIntervalSeconds(word: words[wordIdx].text, wpm: self.wpm)
                    try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
                }

                if Task.isCancelled || !self.isPlaying { return }
                try? await Task.sleep(nanoseconds: 220_000_000)
                if !self.advanceSentenceCursor() {
                    self.isPlaying = false
                    self.persistState()
                    break
                }
            }
        }
    }

    private func advanceSentenceCursor() -> Bool {
        let next = sentenceIndex + 1
        guard next < manifest.sentences.count else { return false }
        sentenceIndex = next
        let sentence = manifest.sentences[next]
        chapterIndex = sentence.ch
        currentTimeMs = sentence.startMs
        highlightedWordCount = 0
        if next % 5 == 0 {
            persistState()
        }
        return true
    }

    private func stopAutoReader() {
        autoReadTask?.cancel()
        autoReadTask = nil
    }

    // MARK: - AI Agent Activity Lifecycle

    func startAgentSession(name: String = "Agent") {
        agentDoneDismissTask?.cancel()
        agentJustFinished = false
        agentName = name.isEmpty ? "Agent" : name
        if !isAgentRunning {
            agentStartedAt = Date()
        }
        isAgentRunning = true
        updateAgentElapsed()
        startAgentTimer()

        if preferences.autoExpandOnAgent {
            isExpanded = true
            onNotchLayoutChanged?()
        }
        if preferences.autoPlayOnAgent && !isPlaying {
            play()
        }
    }

    func stopAgentSession() {
        guard isAgentRunning else { return }
        isAgentRunning = false
        agentTimer?.invalidate()
        agentTimer = nil
        agentJustFinished = true
        NSSound(named: NSSound.Name("Glass"))?.play()

        agentDoneDismissTask?.cancel()
        agentDoneDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.agentJustFinished = false
            if self.preferences.autoCollapseOnAgentDone && !self.isPinned {
                self.pause()
                self.isExpanded = false
                self.onNotchLayoutChanged?()
            }
        }
    }

    func toggleManualAgentSession() {
        if isAgentRunning {
            stopAgentSession()
        } else {
            startAgentSession(name: "Agent")
        }
    }

    private func startAgentTimer() {
        agentTimer?.invalidate()
        agentTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateAgentElapsed()
            }
        }
    }

    private func updateAgentElapsed() {
        guard let started = agentStartedAt else {
            agentElapsedText = "0m 00s"
            return
        }
        let elapsed = max(0, Int(Date().timeIntervalSince(started)))
        let mins = elapsed / 60
        let secs = elapsed % 60
        agentElapsedText = String(format: "%dm %02ds", mins, secs)
    }

    // MARK: - Notch Expansion & Hover Reveal Controls

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        if !expanded {
            isHovered = false
        }
        onNotchLayoutChanged?()
    }

    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        onNotchLayoutChanged?()
    }

    func toggleExpanded() {
        setExpanded(!isExpanded)
    }

    // MARK: - Instant Global Bookmark / Pin to Markdown (Zero Focus Stealing)

    @discardableResult
    func bookmarkCurrentPassage() -> Bool {
        guard let sentence = currentSentence else { return false }
        let chapterTitle = currentChapter?.title ?? "Chapter \(chapterIndex + 1)"

        // If the current sentence is very short (< 50 chars) and there's a previous sentence in the same paragraph,
        // include it so the saved insight has full context!
        var passageText = sentence.text
        if passageText.count < 50 && sentenceIndex > 0 {
            let prev = manifest.sentences[sentenceIndex - 1]
            if prev.ch == sentence.ch && (prev.para == nil || prev.para == sentence.para) {
                passageText = "\(prev.text) \(sentence.text)"
            }
        }

        let record = BookmarkRecord(
            bookTitle: manifest.title,
            chapterTitle: chapterTitle,
            sentenceIndex: sentenceIndex,
            percent: bookProgress.percent,
            text: passageText
        )

        do {
            let inserted = try BookmarkStore.append(record, toPath: preferences.bookmarksMarkdownPath)
            bookmarkFeedbackText = inserted ? "Saved" : "Pinned"
            justBookmarked = true
            NSSound(named: NSSound.Name("Tink"))?.play()

            bookmarkFlashTask?.cancel()
            bookmarkFlashTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard let self, !Task.isCancelled else { return }
                self.justBookmarked = false
            }
            return inserted
        } catch {
            lastImportError = "Bookmark save failed: \(error.localizedDescription)"
            return false
        }
    }
}
