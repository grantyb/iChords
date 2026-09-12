import SwiftUI

/// Renders the song's raw ChordPro source as compact, legible lines.
struct SongSheetView: View {
    let lines: [SheetLine]
    var onChordTap: (String) -> Void = { _ in }
    private let size = Theme.sheetFontSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                row(line)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .environment(\.openURL, OpenURLAction(handler: handleLink))
    }

    private func handleLink(_ url: URL) -> OpenURLAction.Result {
        guard let symbol = RawChordPro.chordSymbol(from: url) else { return .systemAction }
        onChordTap(symbol)
        return .handled
    }

    @ViewBuilder
    private func row(_ line: SheetLine) -> some View {
        switch line.kind {
        case .blank:
            Spacer().frame(height: size * 0.8)
        case .tab(let rows):
            tabGroup(rows)
        case .directive(let text):
            Text(text)
                .font(.system(size: size - 3, design: .monospaced))
                .italic()
                .foregroundColor(Theme.textDim)
                .padding(.vertical, 1)
        case .section(let text):
            Text(text)
                .font(.system(size: size, weight: .bold))
                .foregroundColor(Theme.sectionColor)
                .padding(.top, 6)
                .padding(.bottom, 1)
        case .text(let text):
            Text(RawChordPro.attributed(text, size: size, tappable: true))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 1)
        }
    }

    private func tabGroup(_ rows: [String]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { TabLineView(text: rows[$0]) }
        }
        .padding(.vertical, 2)
    }
}
