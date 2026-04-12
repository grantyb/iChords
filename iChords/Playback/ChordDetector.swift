import AudioKit
import AVFoundation
import Foundation

/// Listens on the microphone and identifies the guitar chord being played.
/// When `songChordNames` is populated, detection is restricted to those chords.
/// When `currentChordName`/`nextChordName` are set, matching is biased toward them.
@MainActor
@Observable
final class ChordDetector {
    var detectedChord: String? = nil
    var confidence: Float = 0          // 0–1; drives badge brightness and fade-out
    private(set) var isListening = false

    // Song context — set by PlayView whenever the playhead moves
    var songChordNames: Set<String> = []
    var currentChordName: String? = nil
    var nextChordName: String? = nil

    // Exposed so LyricListener can install a speech tap on the same mic node
    private(set) var micAVAudioNode: AVAudioNode? = nil

    nonisolated(unsafe) private let engine = AudioEngine()
    private var tap: FFTTap?

    // Smoothing state
    private var chromaAccumulator = [Float](repeating: 0, count: 12)
    private var accumulatedFrames = 0
    private var silentFrames = 0
    private var candidateChord: String? = nil
    private var candidateConsecutive = 0

    private let framesPerUpdate = 3
    private let silenceHoldFrames = 30
    private let candidatesNeeded = 2
    private let energyThreshold: Float = 5.0
    private let scoreThreshold: Float = 0.65
    private let currentBias: Float = 1.2    // score multiplier for current chord
    private let nextBias: Float = 1.5       // score multiplier for next chord

    // MARK: - Lifecycle

    func startListening() async {
        guard !isListening else { return }
        guard await microphonePermissionGranted() else { return }
        let sr = configureAudioSession()
        guard let mic = engine.input else { return }
        installTap(on: mic, sampleRate: sr)
        launchEngine()
    }

    func stopListening() {
        tap?.stop()
        tap = nil
        engine.stop()
        isListening = false
        detectedChord = nil
        confidence = 0
        resetSmoothingState()
    }

    // MARK: - Setup

    private func microphonePermissionGranted() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    @discardableResult
    private func configureAudioSession() -> Float {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement,
                                 options: [.defaultToSpeaker, .mixWithOthers])
        try? session.setActive(true)
        return Float(session.sampleRate)
    }

    private func installTap(on mic: Node, sampleRate: Float) {
        // FFTTap installs a tap on mic.avAudioNode bus 0.
        // Insert a pass-through mixer so LyricListener can tap that node's bus 0 instead.
        let speechMixer = Mixer(mic)
        let silence = Mixer(speechMixer)
        silence.volume = 0
        engine.output = silence
        micAVAudioNode = speechMixer.avAudioNode   // bus 0 is free for LyricListener
        tap = FFTTap(mic, bufferSize: 4096, handler: makeHandler(sampleRate: sampleRate))
        tap?.start()
    }

    nonisolated private func makeHandler(sampleRate: Float) -> ([Float]) -> Void {
        { [weak self] magnitudes in
            let (chroma, energy) = ChordDetector.buildChromagram(from: magnitudes, sampleRate: sampleRate)
            Task { @MainActor [weak self] in
                self?.accumulate(chroma: chroma, energy: energy)
            }
        }
    }

    private func launchEngine() {
        do {
            try engine.start()
            isListening = true
        } catch {
            // Microphone unavailable or permission denied at OS level
        }
    }

    // MARK: - Smoothing

    private func accumulate(chroma: [Float], energy: Float) {
        guard energy >= energyThreshold * 2 else { handleSilence(); return }
        silentFrames = 0
        for i in 0..<12 { chromaAccumulator[i] += chroma[i] }
        accumulatedFrames += 1
        if accumulatedFrames >= framesPerUpdate { flush() }
    }

    private func handleSilence() {
        silentFrames += 1
        confidence *= 0.75   // exponential decay toward 0
        guard silentFrames > silenceHoldFrames else { return }
        detectedChord = nil
        confidence = 0
        candidateChord = nil
        candidateConsecutive = 0
        resetAccumulator()
    }

    private func flush() {
        let (matched, score) = matchChord(accumulator: chromaAccumulator)
        updateConfidence(score: score, energy: chromaAccumulator.reduce(0, +))
        updateCandidate(to: matched)
        resetAccumulator()
    }

    private func updateConfidence(score: Float, energy: Float) {
        guard detectedChord != nil || candidateChord != nil else { return }
        let energyFactor = min(1, energy / (Float(framesPerUpdate) * energyThreshold * 3))
        let scoreFactor = min(1, score / 2.5)
        confidence = energyFactor * scoreFactor
    }

    private func updateCandidate(to chord: String?) {
        if chord == detectedChord {
            candidateChord = nil
            candidateConsecutive = 0
        } else if chord == candidateChord {
            candidateConsecutive += 1
            if candidateConsecutive >= candidatesNeeded { promoteCandidate() }
        } else {
            candidateChord = chord
            candidateConsecutive = 1
        }
    }

    private func promoteCandidate() {
        detectedChord = candidateChord
        candidateChord = nil
        candidateConsecutive = 0
    }

    private func resetAccumulator() {
        chromaAccumulator = [Float](repeating: 0, count: 12)
        accumulatedFrames = 0
    }

    private func resetSmoothingState() {
        resetAccumulator()
        silentFrames = 0
        candidateChord = nil
        candidateConsecutive = 0
    }

    // MARK: - Chromagram (nonisolated — called from audio thread)

    nonisolated private static func buildChromagram(from magnitudes: [Float], sampleRate: Float) -> (chroma: [Float], energy: Float) {
        let binWidth = sampleRate / Float(magnitudes.count * 2)
        var chroma = [Float](repeating: 0, count: 12)
        var energy: Float = 0

        for (bin, magnitude) in magnitudes.enumerated() {
            let freq = Float(bin) * binWidth
            guard freq >= 80, freq <= 2_000 else { continue }
            let midi = 12 * log2f(freq / 440) + 69
            let pc = ((Int(midi.rounded()) % 12) + 12) % 12
            chroma[pc] += magnitude
            energy += magnitude
        }

        return (chroma, energy)
    }

    // MARK: - Matching

    /// Normalizes the accumulated chroma, applies bias toward current/next chords,
    /// and returns the best-matching chord name and its raw score.
    private func matchChord(accumulator: [Float]) -> (String?, Float) {
        let peak = accumulator.max() ?? 0
        guard peak > 0 else { return (nil, 0) }
        let chroma = accumulator.map { $0 / peak }

        let candidates = songChordNames.isEmpty
            ? ChordDetector.chordTemplates
            : ChordDetector.chordTemplates.filter { songChordNames.contains($0.0) }

        var bestScore = scoreThreshold
        var bestName: String? = nil

        for (name, template) in candidates {
            var score = zip(chroma, template).map(*).reduce(0, +)
            if name == nextChordName { score *= nextBias }
            else if name == currentChordName { score *= currentBias }
            if score > bestScore { bestScore = score; bestName = name }
        }
        return (bestName, bestScore)
    }

    // MARK: - Chord templates

    nonisolated private static let noteNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    nonisolated private static let chordTemplates: [(String, [Float])] = {
        var templates: [(String, [Float])] = []
        for root in 0..<12 {
            templates.append((noteNames[root], majorTemplate(root: root)))
            templates.append((noteNames[root] + "m", minorTemplate(root: root)))
            templates.append((noteNames[root] + "7", dominant7Template(root: root)))
            templates.append((noteNames[root] + "m7", minor7Template(root: root)))
            templates.append((noteNames[root] + "sus2", sus2Template(root: root)))
            templates.append((noteNames[root] + "sus4", sus4Template(root: root)))
            templates.append((noteNames[root] + "add4", add4Template(root: root)))
        }
        return templates
    }()

    nonisolated private static func majorTemplate(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 4) % 12] = 0.8; t[(root + 7) % 12] = 0.5
        return t
    }

    nonisolated private static func minorTemplate(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 3) % 12] = 0.8; t[(root + 7) % 12] = 0.5
        return t
    }

    nonisolated private static func dominant7Template(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 4) % 12] = 0.8; t[(root + 7) % 12] = 0.5; t[(root + 10) % 12] = 0.7
        return t
    }

    nonisolated private static func minor7Template(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 3) % 12] = 0.8; t[(root + 7) % 12] = 0.5; t[(root + 10) % 12] = 0.7
        return t
    }

    nonisolated private static func sus2Template(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 2) % 12] = 0.8; t[(root + 7) % 12] = 0.5
        return t
    }

    nonisolated private static func sus4Template(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 5) % 12] = 0.8; t[(root + 7) % 12] = 0.5
        return t
    }

    nonisolated private static func add4Template(root: Int) -> [Float] {
        var t = [Float](repeating: 0, count: 12)
        t[root] = 1.0; t[(root + 4) % 12] = 0.8; t[(root + 5) % 12] = 0.5; t[(root + 7) % 12] = 0.5
        return t
    }
}
