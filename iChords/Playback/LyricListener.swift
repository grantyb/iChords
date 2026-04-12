import AVFoundation
import Speech
import Foundation

/// Transcribes the singer's voice in real time and fuzzy-matches the words
/// against the song's lyric lines, advancing the playhead when a match is found.
@MainActor
@Observable
final class LyricListener {
    /// Last few heard words, for the ticker display.
    var heardWordsDisplay: String = ""
    /// Called with the best-matching song-line index when lyrics are recognised.
    var onMatch: ((Int) -> Void)? = nil
    private(set) var isListening = false

    // Lyric data
    private var lyricLines: [(songLineIndex: Int, words: [String])] = []
    private var currentSongLineIndex = 0

    // Speech
    private let recognizer = SFSpeechRecognizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private weak var micNode: AVAudioNode?
    private var tapInstalled = false

    // Word accumulation across recognition sessions
    private var persistedWords: [String] = []
    private var sessionWords: [String] = []
    private let displayWindow = 8
    private let matchWindow = 20
    private let maxPersisted = 50

    // MARK: - Configuration

    func configure(lines: [(songLineIndex: Int, text: String)]) {
        lyricLines = lines.compactMap { entry in
            let words = tokenize(entry.text)
            return words.isEmpty ? nil : (entry.songLineIndex, words)
        }
    }

    func updateCurrentLine(_ index: Int) {
        currentSongLineIndex = index
    }

    // MARK: - Lifecycle

    /// Must be called after ChordDetector has started so the AudioKit engine is running.
    func startListening(on node: AVAudioNode) async {
        guard !isListening else { return }
        guard await speechPermissionGranted() else { return }
        micNode = node
        beginSession()
    }

    func stopListening() {
        endSession()
        isListening = false
        heardWordsDisplay = ""
        persistedWords = []
        sessionWords = []
    }

    // MARK: - Session management

    private func beginSession() {
        request = SFSpeechAudioBufferRecognitionRequest()
        request?.shouldReportPartialResults = true
        request?.addsPunctuation = false

        guard let node = micNode else { return }
        let format = node.outputFormat(forBus: 0)
        guard let req = request else { return }
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: makeTapBlock(request: req))
        tapInstalled = true

        task = recognizer?.recognitionTask(with: request!, resultHandler: makeResultHandler())
        isListening = true
    }

    nonisolated private func makeTapBlock(request: SFSpeechAudioBufferRecognitionRequest) -> (AVAudioPCMBuffer, AVAudioTime) -> Void {
        { buffer, _ in request.append(buffer) }
    }

    nonisolated private func makeResultHandler() -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let wasCancelled = (error as? NSError)?.code == 301
            let hasError = error != nil
            Task { @MainActor [weak self] in
                self?.handleResult(text: text, isFinal: isFinal, wasCancelled: wasCancelled, hasError: hasError)
            }
        }
    }

    private func endSession() {
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil
        removeTap()
    }

    private func removeTap() {
        guard tapInstalled, let node = micNode else { return }
        node.removeTap(onBus: 0)
        tapInstalled = false
    }

    private func handleResult(text: String?, isFinal: Bool, wasCancelled: Bool, hasError: Bool) {
        if let text {
            sessionWords = tokenize(text)
            refreshDisplay()
            matchLyrics()
        }
        if !wasCancelled && (isFinal || hasError) {
            saveSessionAndRestart()
        }
    }

    private func saveSessionAndRestart() {
        persistedWords = Array((persistedWords + sessionWords).suffix(maxPersisted))
        sessionWords = []
        endSession()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            self.beginSession()
        }
    }

    // MARK: - Display

    private func refreshDisplay() {
        let all = (persistedWords + sessionWords).suffix(displayWindow)
        heardWordsDisplay = all.joined(separator: " ")
    }

    // MARK: - Matching

    private func matchLyrics() {
        let window = Array((persistedWords + sessionWords).suffix(matchWindow))
        guard !window.isEmpty, !lyricLines.isEmpty else { return }

        let windowSet = Set(window)
        var bestScore: Float = 0.4
        var bestIdx: Int? = nil

        for (songLineIndex, lineWords) in lyricLines where songLineIndex >= currentSongLineIndex {
            let matches = lineWords.filter { windowSet.contains($0) }.count
            let score = Float(matches) / Float(lineWords.count)
            if score > bestScore { bestScore = score; bestIdx = songLineIndex }
        }

        if let idx = bestIdx, idx != currentSongLineIndex {
            onMatch?(idx)
        }
    }

    // MARK: - Helpers

    private func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private func speechPermissionGranted() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
    }
}
