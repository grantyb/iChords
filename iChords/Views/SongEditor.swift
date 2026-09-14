import SwiftUI

/// The chord sheet in edit mode: one row per line, with a tap to open the line editor,
/// a swipe to delete or duplicate it, and reordering behind the toolbar's Reorder
/// toggle — a List in edit mode suppresses swipe actions, so it can't offer both.
struct SongEditor<Header: View>: View {
    @Bindable var controller: EditModeController
    let onChange: () -> Void
    @ViewBuilder let header: () -> Header

    var body: some View {
        List {
            header()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            ForEach(controller.lines) { line in
                row(line)
            }
            .onMove { from, to in
                controller.move(from: from, to: to)
                onChange()
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(controller.isReordering ? .active : .inactive))
    }

    private func row(_ line: EditableLine) -> some View {
        EditableLineRow(line: line, sectionName: controller.sectionName)
            .contentShape(.rect)
            .onTapGesture { controller.editingLine = line }
            .swipeActions(edge: .leading) {
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    controller.duplicate(id: line.id)
                    onChange()
                }
                .tint(Theme.accent)
            }
            .swipeActions(edge: .trailing) {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    controller.delete(id: line.id)
                    onChange()
                }
            }
    }
}

/// One ChordPro line, drawn the way its kind deserves.
private struct EditableLineRow: View {
    let line: EditableLine
    let sectionName: (String) -> String

    private var trimmed: String { line.text.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var content: some View {
        if trimmed.isEmpty {
            blankLine
        } else if RawChordPro.isTabGroup(line.text) {
            tabGroup
        } else if RawChordPro.isSectionHeader(trimmed) {
            Text(sectionName(trimmed).uppercased())
                .font(.system(.caption, design: .monospaced).bold())
                .foregroundStyle(Theme.section)
                .tracking(1)
                .padding(.vertical, 4)
        } else if RawChordPro.isDirective(trimmed) {
            Text(trimmed)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .italic()
                .padding(.vertical, 2)
        } else {
            Text(RawChordPro.attributed(trimmed, size: 14))
                .lineLimit(3)
                .padding(.vertical, 2)
        }
    }

    private var blankLine: some View {
        Label("blank line", systemImage: "return")
            .font(.caption2)
            .foregroundStyle(.quaternary)
            .padding(.vertical, 4)
    }

    private var tabGroup: some View {
        VStack(spacing: 0) {
            ForEach(Array(line.text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, tabLine in
                TabLineView(text: tabLine)
            }
        }
        .padding(.vertical, 2)
    }
}
