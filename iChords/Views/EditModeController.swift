import SwiftUI
import SwiftData

@MainActor
@Observable
final class EditModeController {
    var lines: [EditableLine] = []
    var editingLine: EditableLine? = nil

    func load(from song: Song) {
        let rawLines = song.chords.components(separatedBy: "\n")
        var result: [EditableLine] = []
        var i = 0
        while i < rawLines.count {
            if RawChordPro.isTabLine(rawLines[i]) {
                var j = i + 1
                while j < rawLines.count && RawChordPro.isTabLine(rawLines[j]) { j += 1 }
                result.append(EditableLine(text: rawLines[i..<j].joined(separator: "\n")))
                i = j
            } else {
                result.append(EditableLine(text: rawLines[i]))
                i += 1
            }
        }
        lines = result
    }

    func save(to song: Song, context: ModelContext) {
        let text = lines.map(\.text).joined(separator: "\n")
        song.chords = text
        ChordVersion.saveNewVersion(for: song, text: text, context: context)
    }

    func update(id: UUID, text: String) {
        guard let idx = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[idx].text = text
    }

    func delete(id: UUID) {
        lines.removeAll { $0.id == id }
    }

    func duplicate(id: UUID) {
        guard let idx = lines.firstIndex(where: { $0.id == id }) else { return }
        lines.insert(EditableLine(text: lines[idx].text), at: idx + 1)
        ensureTabGroupSpacing()
    }

    func move(from: IndexSet, to: Int) {
        lines.move(fromOffsets: from, toOffset: to)
        ensureTabGroupSpacing()
    }

    // MARK: - Row rendering helpers

    func sectionName(_ text: String) -> String {
        if let r = text.range(of: #"(?<=:\s)[\w ]+(?=\})"#, options: .regularExpression) {
            return String(text[r])
        }
        return text.hasSuffix(":") ? String(text.dropLast()).trimmingCharacters(in: .whitespaces) : text
    }

    // MARK: - Private

    private func ensureTabGroupSpacing() {
        var i = lines.count - 1
        while i >= 0 {
            guard RawChordPro.isTabGroup(lines[i].text) else { i -= 1; continue }
            if i < lines.count - 1,
               !lines[i + 1].text.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.insert(EditableLine(text: ""), at: i + 1)
            }
            if i > 0,
               !lines[i - 1].text.trimmingCharacters(in: .whitespaces).isEmpty {
                lines.insert(EditableLine(text: ""), at: i)
            }
            i -= 1
        }
    }
}
