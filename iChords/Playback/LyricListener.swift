import AVFoundation
import Speech
import Foundation

/// Transcribes the singer's voice in real time and uses Viterbi tracking
/// to follow along with the song's lyrics at beat-level granularity.
@MainActor
@Observable
final class LyricListener {
    /// Last few heard words, for the ticker display.
    var heardWordsDisplay: String = ""
    /// Called with (songLineIndex, beatArrayIndex) when position advances.
    var onMatch: ((Int, Int) -> Void)? = nil
    private(set) var isListening = false

    // Flat word sequence from the song
    private var songWords: [SongWord] = []

    // Viterbi tracking state
    private var viterbiScores: [Int: Float] = [:]
    private var trackingIndex: Int = 0
    private var lastEmittedLine: Int = -1
    private var lastEmittedBeat: Int = -1

    // Timed word buffer (words expire after wordLifetime)
    private var timedWords: [TimedWord] = []
    private var lastSessionWordCount = 0

    // Speech recognition
    private let recognizer = SFSpeechRecognizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var restartTask: Task<Void, Never>?
    private weak var micNode: AVAudioNode?
    private var tapInstalled = false

    // Tuning
    private let wordLifetime: TimeInterval = 1.5
    private let displayWindow = 8
    private let windowAhead = 50
    private let windowBehind = 3
    private let pruneThreshold: Float = 8.0

    // Viterbi transition log-probabilities
    private let logSelf: Float = -1.6       // stay at same word
    private let logForward1: Float = -0.8   // advance 1 word
    private let logForward2: Float = -1.6   // skip 1 word
    private let logForward3: Float = -2.3   // skip 2 words
    private let logForward4: Float = -3.0   // skip 3 words

    // Viterbi emission log-probabilities
    private let emitMatch: Float = -0.22    // exact word match
    private let emitPartial: Float = -1.2   // prefix match (≥3 chars)
    private let emitMiss: Float = -3.9      // no match

    // MARK: - Types

    struct SongWord {
        let word: String
        let songLineIndex: Int
        let beatArrayIndex: Int
    }

    struct TimedWord {
        let word: String
        let timestamp: Date
    }

    // MARK: - Configuration

    func configure(songLines: [SongLine], parsedLines: [ChordProLine]) {
        songWords = buildWordSequence(songLines: songLines, parsedLines: parsedLines)
        resetTracking()
    }

    func updateCurrentLine(_ index: Int) {
        guard let idx = songWords.firstIndex(where: { $0.songLineIndex >= index }) else { return }
        guard idx > trackingIndex else { return }
        trackingIndex = idx
        viterbiScores = [:]
    }

    // MARK: - Build flat word sequence

    private func buildWordSequence(songLines: [SongLine], parsedLines: [ChordProLine]) -> [SongWord] {
        var words: [SongWord] = []
        for (slIdx, sl) in songLines.enumerated() {
            guard sl.kind != .tab, sl.parsedLineIndex < parsedLines.count else { continue }
            appendWordsForLine(slIdx: slIdx, sl: sl, pLine: parsedLines[sl.parsedLineIndex], into: &words)
        }
        return words
    }

    private func appendWordsForLine(slIdx: Int, sl: SongLine, pLine: ChordProLine, into words: inout [SongWord]) {
        var chordOrdinal = 0
        for chunk in pLine.chunks {
            let beatIdx = beatArrayIndex(for: chunk, chordOrdinal: &chordOrdinal, in: sl)
            for w in tokenize(chunk.lyric) {
                words.append(SongWord(word: w, songLineIndex: slIdx, beatArrayIndex: beatIdx))
            }
        }
    }

    private func beatArrayIndex(for chunk: ChordChunk, chordOrdinal: inout Int, in sl: SongLine) -> Int {
        if chunk.chord != nil {
            let idx = min(chordOrdinal, max(0, sl.beats.count - 1))
            chordOrdinal += 1
            return idx
        }
        return 0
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
        timedWords = []
        resetTracking()
    }

    // MARK: - Session management

    private func beginSession() {
        guard !tapInstalled else { return }
        request = SFSpeechAudioBufferRecognitionRequest()
        request?.shouldReportPartialResults = true
        request?.addsPunctuation = false
        guard let node = micNode, let req = request else { return }
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: makeTapBlock(request: req))
        tapInstalled = true
        task = recognizer?.recognitionTask(with: req, resultHandler: makeResultHandler())
        isListening = true
        lastSessionWordCount = 0
    }

    nonisolated private func makeTapBlock(
        request: SFSpeechAudioBufferRecognitionRequest
    ) -> (AVAudioPCMBuffer, AVAudioTime) -> Void {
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
        restartTask?.cancel(); restartTask = nil
        task?.cancel(); task = nil
        request?.endAudio(); request = nil
        removeTap()
    }

    private func removeTap() {
        guard tapInstalled, let node = micNode else { return }
        node.removeTap(onBus: 0)
        tapInstalled = false
    }

    // MARK: - Result handling

    private func handleResult(text: String?, isFinal: Bool, wasCancelled: Bool, hasError: Bool) {
        if let text { processPartialResult(text) }
        if !wasCancelled && (isFinal || hasError) { restartSession() }
    }

    private func processPartialResult(_ text: String) {
        let words = tokenize(text)
        let newWords = Array(words.dropFirst(lastSessionWordCount))
        lastSessionWordCount = words.count
        processNewWords(newWords)
    }

    private func restartSession() {
        lastSessionWordCount = 0
        endSession()
        restartTask?.cancel()
        restartTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self.beginSession()
        }
    }

    // MARK: - Word processing

    private func processNewWords(_ words: [String]) {
        guard !words.isEmpty else { return }
        let now = Date()
        for w in words {
            timedWords.append(TimedWord(word: w, timestamp: now))
            viterbiStep(observed: w)
        }
        expireOldWords()
        refreshDisplay()
        emitPosition()
    }

    private func expireOldWords() {
        let cutoff = Date().addingTimeInterval(-wordLifetime)
        timedWords.removeAll { $0.timestamp < cutoff }
    }

    private func refreshDisplay() {
        let recent = timedWords.suffix(displayWindow)
        heardWordsDisplay = recent.map { $0.word }.joined(separator: " ")
    }

    // MARK: - Viterbi tracking

    private func viterbiStep(observed: String) {
        guard !songWords.isEmpty else { return }
        var newScores: [Int: Float] = [:]
        if viterbiScores.isEmpty {
            seedScores(observed: observed, into: &newScores)
        } else {
            propagateScores(observed: observed, into: &newScores)
        }
        pruneScores(&newScores)
        viterbiScores = newScores
        updateTrackingIndex()
    }

    private func seedScores(observed: String, into scores: inout [Int: Float]) {
        let lo = max(0, trackingIndex - windowBehind)
        let hi = min(songWords.count, trackingIndex + windowAhead)
        for i in lo..<hi {
            scores[i] = emissionLogScore(observed: observed, expected: songWords[i].word)
        }
    }

    private func propagateScores(observed: String, into newScores: inout [Int: Float]) {
        let transitions = [(0, logSelf), (1, logForward1), (2, logForward2), (3, logForward3), (4, logForward4)]
        for (pos, score) in viterbiScores {
            for (offset, logProb) in transitions {
                let newPos = pos + offset
                guard newPos >= 0, newPos < songWords.count else { continue }
                let emit = emissionLogScore(observed: observed, expected: songWords[newPos].word)
                let candidate = score + logProb + emit
                if candidate > (newScores[newPos] ?? -Float.infinity) {
                    newScores[newPos] = candidate
                }
            }
        }
    }

    private func emissionLogScore(observed: String, expected: String) -> Float {
        if observed == expected { return emitMatch }
        if observed.count >= 3, expected.count >= 3, observed.commonPrefix(with: expected).count >= 3 {
            return emitPartial
        }
        return emitMiss
    }

    private func pruneScores(_ scores: inout [Int: Float]) {
        guard let best = scores.values.max() else { return }
        scores = scores.filter { $0.value > best - pruneThreshold }
    }

    private func updateTrackingIndex() {
        if let best = viterbiScores.max(by: { $0.value < $1.value }) {
            trackingIndex = best.key
        }
    }

    private func resetTracking() {
        viterbiScores = [:]
        trackingIndex = 0
        lastSessionWordCount = 0
        lastEmittedLine = -1
        lastEmittedBeat = -1
    }

    // MARK: - Position emission

    private func emitPosition() {
        guard trackingIndex < songWords.count else { return }
        let sw = songWords[trackingIndex]
        guard sw.songLineIndex != lastEmittedLine || sw.beatArrayIndex != lastEmittedBeat else { return }
        lastEmittedLine = sw.songLineIndex
        lastEmittedBeat = sw.beatArrayIndex
        onMatch?(sw.songLineIndex, sw.beatArrayIndex)
    }

    // MARK: - Helpers

    private func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private func speechPermissionGranted() async -> Bool {
        await withCheckedContinuation { cont in
            LyricListener.requestSpeechAuth(cont)
        }
    }

    nonisolated private static func requestSpeechAuth(_ cont: CheckedContinuation<Bool, Never>) {
        SFSpeechRecognizer.requestAuthorization { status in
            cont.resume(returning: status == .authorized)
        }
    }
}
