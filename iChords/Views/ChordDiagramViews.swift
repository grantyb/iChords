import SwiftUI

/// Fretboard diagram: six vertical strings, five frets, dots with finger numbers.
struct GuitarChordDiagram: View {
    let voicing: GuitarVoicing
    private let fretCount = 5

    var body: some View {
        Canvas { context, size in
            let grid = Grid(size: size, fretCount: fretCount)
            drawStringsAndFrets(context, grid)
            drawNut(context, grid)
            drawStringMarkers(context, grid)
            drawBarres(context, grid)
            drawDots(context, grid)
            drawBaseFretLabel(context, grid)
        }
        .aspectRatio(0.8, contentMode: .fit)
    }

    private struct Grid {
        let left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat
        let stringGap: CGFloat, fretGap: CGFloat

        init(size: CGSize, fretCount: Int) {
            left = size.width * 0.22; top = size.height * 0.14
            width = size.width * 0.62; height = size.height * 0.8
            stringGap = width / 5; fretGap = height / CGFloat(fretCount)
        }

        func x(_ string: Int) -> CGFloat { left + CGFloat(string) * stringGap }
        func y(fretRow: Int) -> CGFloat { top + (CGFloat(fretRow) - 0.5) * fretGap }
    }

    private func row(for fret: Int) -> Int { fret - voicing.baseFret + 1 }

    private func drawStringsAndFrets(_ context: GraphicsContext, _ g: Grid) {
        var path = Path()
        for s in 0..<6 { path.move(to: CGPoint(x: g.x(s), y: g.top)); path.addLine(to: CGPoint(x: g.x(s), y: g.top + g.height)) }
        for f in 0...fretCount { let y = g.top + CGFloat(f) * g.fretGap; path.move(to: CGPoint(x: g.left, y: y)); path.addLine(to: CGPoint(x: g.left + g.width, y: y)) }
        context.stroke(path, with: .color(Theme.textDim), lineWidth: 1)
    }

    private func drawNut(_ context: GraphicsContext, _ g: Grid) {
        guard voicing.baseFret == 1 else { return }
        let nut = Path(CGRect(x: g.left - 1, y: g.top - 3, width: g.width + 2, height: 4))
        context.fill(nut, with: .color(Theme.text))
    }

    private func drawStringMarkers(_ context: GraphicsContext, _ g: Grid) {
        for (s, fret) in voicing.frets.enumerated() where fret == nil || fret == 0 {
            let label = Text(fret == nil ? "×" : "○").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.textDim)
            context.draw(context.resolve(label), at: CGPoint(x: g.x(s), y: g.top - 14), anchor: .center)
        }
    }

    private func drawBarres(_ context: GraphicsContext, _ g: Grid) {
        for (fret, strings) in barreSpans() {
            let y = g.y(fretRow: row(for: fret))
            let rect = CGRect(x: g.x(strings.lowerBound) - 9, y: y - 9, width: g.x(strings.upperBound) - g.x(strings.lowerBound) + 18, height: 18)
            context.fill(Path(roundedRect: rect, cornerRadius: 9), with: .color(Theme.accent))
        }
    }

    /// Strings spanned by a single finger on one fret across 3+ strings.
    private func barreSpans() -> [(Int, ClosedRange<Int>)] {
        var byFinger: [Int: (fret: Int, strings: [Int])] = [:]
        for (s, fret) in voicing.frets.enumerated() {
            guard let fret, fret > 0, voicing.fingers[s] > 0 else { continue }
            let finger = voicing.fingers[s]
            if byFinger[finger]?.fret ?? fret == fret { byFinger[finger, default: (fret, [])].strings.append(s) }
        }
        return byFinger.values.filter { $0.strings.count >= 3 }.map { ($0.fret, $0.strings.min()!...$0.strings.max()!) }
    }

    private func drawDots(_ context: GraphicsContext, _ g: Grid) {
        for (s, fret) in voicing.frets.enumerated() {
            guard let fret, fret > 0 else { continue }
            let center = CGPoint(x: g.x(s), y: g.y(fretRow: row(for: fret)))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)), with: .color(Theme.accent))
            guard voicing.fingers[s] > 0 else { continue }
            let label = Text("\(voicing.fingers[s])").font(.system(size: 11, weight: .bold)).foregroundColor(.black)
            context.draw(context.resolve(label), at: center, anchor: .center)
        }
    }

    private func drawBaseFretLabel(_ context: GraphicsContext, _ g: Grid) {
        guard voicing.baseFret > 1 else { return }
        let label = Text("\(voicing.baseFret)fr").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.textDim)
        context.draw(context.resolve(label), at: CGPoint(x: g.left - 6, y: g.y(fretRow: 1)), anchor: .trailing)
    }
}

/// Horizontal neck, nut at the left, twelve frets, with every chord tone marked.
/// High e is the top string, as on a fretboard chart.
struct FretboardDiagram: View {
    let chord: Chord
    private let fretCount = 12
    private let openPitches = [4, 9, 2, 7, 11, 4]   // low E to high e
    private let markerFrets = [3, 5, 7, 9, 12]

    var body: some View {
        Canvas { context, size in
            let g = Grid(size: size, fretCount: fretCount)
            drawMarkers(context, g)
            drawFrets(context, g)
            drawStrings(context, g)
            drawNut(context, g)
            drawTones(context, g)
        }
        .aspectRatio(2.6, contentMode: .fit)
    }

    private struct Grid {
        let left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat
        let fretGap: CGFloat, stringGap: CGFloat

        init(size: CGSize, fretCount: Int) {
            left = size.width * 0.07; top = size.height * 0.1
            width = size.width * 0.9; height = size.height * 0.8
            fretGap = width / CGFloat(fretCount); stringGap = height / 5
        }

        /// Row 0 is high e at the top; string index 5 (high e) maps to row 0.
        func y(string: Int) -> CGFloat { top + CGFloat(5 - string) * stringGap }
        func fretLine(_ fret: Int) -> CGFloat { left + CGFloat(fret) * fretGap }
        func x(fret: Int) -> CGFloat { fret == 0 ? left - fretGap * 0.45 : fretLine(fret) - fretGap / 2 }
    }

    private func drawMarkers(_ context: GraphicsContext, _ g: Grid) {
        for fret in markerFrets {
            let count = fret == 12 ? 2 : 1
            for i in 0..<count {
                let y = g.top + g.height * (count == 1 ? 0.5 : (i == 0 ? 0.3 : 0.7))
                let center = CGPoint(x: g.x(fret: fret), y: y)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(Theme.textDim.opacity(0.35)))
            }
        }
    }

    private func drawFrets(_ context: GraphicsContext, _ g: Grid) {
        var path = Path()
        for f in 1...fretCount { path.move(to: CGPoint(x: g.fretLine(f), y: g.top)); path.addLine(to: CGPoint(x: g.fretLine(f), y: g.top + g.height)) }
        context.stroke(path, with: .color(Theme.textDim), lineWidth: 1)
    }

    private func drawStrings(_ context: GraphicsContext, _ g: Grid) {
        for s in 0..<6 {
            var path = Path()
            path.move(to: CGPoint(x: g.left, y: g.y(string: s))); path.addLine(to: CGPoint(x: g.left + g.width, y: g.y(string: s)))
            context.stroke(path, with: .color(Theme.text), lineWidth: 2.2 - CGFloat(s) * 0.3)
        }
    }

    private func drawNut(_ context: GraphicsContext, _ g: Grid) {
        context.fill(Path(CGRect(x: g.left - 2, y: g.top - 2, width: 4, height: g.height + 4)), with: .color(Theme.text))
    }

    private func drawTones(_ context: GraphicsContext, _ g: Grid) {
        for s in 0..<6 {
            for fret in 0...fretCount {
                let pitchClass = (openPitches[s] + fret) % 12
                guard chord.pitchClasses.contains(pitchClass) else { continue }
                drawTone(context, pitchClass, at: CGPoint(x: g.x(fret: fret), y: g.y(string: s)))
            }
        }
    }

    private func drawTone(_ context: GraphicsContext, _ pitchClass: Int, at center: CGPoint) {
        let isRoot = pitchClass == chord.rootPitchClass
        context.fill(Path(ellipseIn: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)), with: .color(isRoot ? Theme.sectionColor : Theme.accent))
        let label = Text(NoteName.name(for: pitchClass, flats: chord.prefersFlats)).font(.system(size: 9, weight: .bold)).foregroundColor(.black)
        context.draw(context.resolve(label), at: center, anchor: .center)
    }
}

/// Two-octave keyboard from C showing one voicing of the chord (see `Chord.pianoKeys`).
struct PianoChordDiagram: View {
    let chord: Chord
    var keys: [Int]

    init(chord: Chord, keys: [Int]? = nil) {
        self.chord = chord
        self.keys = keys ?? chord.pianoKeys
    }
    private let whiteOffsets = [0, 2, 4, 5, 7, 9, 11]
    private let blackOffsets = [1, 3, 6, 8, 10]

    var body: some View {
        Canvas { context, size in
            let keyWidth = size.width / 14
            drawWhiteKeys(context, size: size, keyWidth: keyWidth)
            drawBlackKeys(context, size: size, keyWidth: keyWidth)
        }
        .aspectRatio(3.2, contentMode: .fit)
    }

    private func isSounding(_ key: Int) -> Bool { keys.contains(key) }
    private func isRoot(_ key: Int) -> Bool { key % 12 == chord.rootPitchClass }

    private func keyColor(_ key: Int, base: Color) -> Color {
        guard isSounding(key) else { return base }
        return isRoot(key) ? Theme.sectionColor : Theme.accent
    }

    private func drawWhiteKeys(_ context: GraphicsContext, size: CGSize, keyWidth: CGFloat) {
        for i in 0..<14 {
            let key = (i / 7) * 12 + whiteOffsets[i % 7]
            let rect = CGRect(x: CGFloat(i) * keyWidth, y: 0, width: keyWidth, height: size.height).insetBy(dx: 0.75, dy: 0)
            context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(keyColor(key, base: Theme.text)))
            if isSounding(key) { drawNoteName(context, key, at: CGPoint(x: rect.midX, y: size.height - 12)) }
        }
    }

    private func drawBlackKeys(_ context: GraphicsContext, size: CGSize, keyWidth: CGFloat) {
        let blackAfterWhite = [0, 1, 3, 4, 5]   // white-key indices within the octave that have a black key to their right
        for octave in 0..<2 {
            for (k, whiteIndex) in blackAfterWhite.enumerated() {
                let key = octave * 12 + blackOffsets[k]
                let x = (CGFloat(octave * 7 + whiteIndex) + 0.65) * keyWidth
                let rect = CGRect(x: x, y: 0, width: keyWidth * 0.7, height: size.height * 0.62)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(keyColor(key, base: Theme.bg)))
                if isSounding(key) { drawNoteName(context, key, at: CGPoint(x: rect.midX, y: rect.maxY - 10)) }
            }
        }
    }

    private func drawNoteName(_ context: GraphicsContext, _ key: Int, at point: CGPoint) {
        let name = NoteName.name(for: key % 12, flats: chord.prefersFlats)
        let label = Text(name).font(.system(size: 9, weight: .bold)).foregroundColor(.black)
        context.draw(context.resolve(label), at: point, anchor: .center)
    }
}
