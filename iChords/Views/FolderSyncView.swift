import SwiftUI
import SwiftData

/// Keeps the library in step with a folder of .chordpro files: import the new ones,
/// update the changed ones, or open a single file.
struct FolderSyncView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(SongFileSync.self) private var fileSync
    @Environment(\.dismiss) private var dismiss

    @State private var sync: FolderSync?
    @State private var picker: DocumentPicker.Mode?
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            content
                .background(Color(.systemBackground))
                .navigationTitle("Chords folder")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
                .toolbarBackground(Color(.secondarySystemBackground), for: .navigationBar)
        }
        .sheet(item: $picker) { mode in DocumentPicker(mode: mode) { handlePick($0, mode: mode) } }
        .alert("Couldn't sync", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK") { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .task { await start() }
    }

    @ViewBuilder
    private var content: some View {
        if let sync {
            List {
                folderSection(sync)
                if sync.folderURL != nil { actionsSection(sync); filesSection(sync) }
                singleFileSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .onChange(of: sync.lastError) { if let error = sync.lastError { importError = error } }
        } else {
            ProgressView().tint(Theme.accent)
        }
    }

    // MARK: - Sections

    private func folderSection(_ sync: FolderSync) -> some View {
        Section {
            HStack {
                Image(systemName: "folder").foregroundColor(Theme.accent)
                Text(sync.folderName ?? "No folder chosen").foregroundColor(Color.primary)
                Spacer()
                Button(sync.folderURL == nil ? "Choose…" : "Change…") { picker = .openFolder }
                    .foregroundColor(Theme.accent)
            }
        } footer: {
            Text("Pick the folder where you keep your .chordpro files, for example in iCloud Drive.")
        }
        .listRowBackground(Color(.secondarySystemBackground))
    }

    private func actionsSection(_ sync: FolderSync) -> some View {
        Section {
            actionRow("Import \(sync.newEntries.count) new", icon: "plus.circle", enabled: !sync.newEntries.isEmpty) {
                Task { await sync.sync(sync.newEntries) }
            }
            actionRow("Update \(sync.changedEntries.count) changed", icon: "arrow.triangle.2.circlepath", enabled: !sync.changedEntries.isEmpty) {
                Task { await sync.sync(sync.changedEntries) }
            }
            actionRow("Sync everything", icon: "checkmark.circle", enabled: sync.entries.contains(where: \.needsSync)) {
                Task { await sync.sync(sync.entries.filter(\.needsSync)) }
            }
        }
        .listRowBackground(Color(.secondarySystemBackground))
        .disabled(sync.isWorking)
    }

    private func actionRow(_ title: String, icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .foregroundColor(enabled ? Theme.accent : Color.secondary)
        }
        .disabled(!enabled)
    }

    private func filesSection(_ sync: FolderSync) -> some View {
        Section {
            if sync.entries.isEmpty && !sync.isWorking {
                Text("No .chordpro files in this folder.").foregroundColor(Color.secondary)
            }
            ForEach(sync.entries) { entry in
                fileRow(entry) { Task { await sync.sync([entry]) } }
            }
        } header: {
            HStack {
                Text(filesHeader(sync))
                Spacer()
                if sync.isWorking { ProgressView().tint(Theme.accent).scaleEffect(0.8) }
            }
        }
        .listRowBackground(Color(.secondarySystemBackground))
    }

    private func filesHeader(_ sync: FolderSync) -> String {
        guard let progress = sync.progress else { return "Files" }
        return "Syncing \(progress.done + 1) of \(progress.total): \(progress.current)"
    }

    private func fileRow(_ entry: FolderSync.Entry, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).foregroundColor(Color.primary).lineLimit(1)
                    if let modified = entry.modified {
                        Text(modified.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundColor(Color.secondary)
                    }
                }
                Spacer()
                statusBadge(entry.status)
            }
        }
        .disabled(!entry.needsSync)
        .listRowBackground(entry.status == .changed ? Theme.section.opacity(0.12) : Color(.secondarySystemBackground))
    }

    private func statusBadge(_ status: FolderSync.Status) -> some View {
        Text(status.rawValue.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.5)
            .foregroundColor(badgeColor(status))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(badgeColor(status).opacity(0.15))
            .cornerRadius(4)
    }

    private func badgeColor(_ status: FolderSync.Status) -> Color {
        switch status {
        case .new: Theme.accent
        case .changed, .notDownloaded: Theme.section
        case .upToDate: Color.secondary
        }
    }

    private var singleFileSection: some View {
        Section {
            Button { picker = .open } label: {
                Label("Open a single file…", systemImage: "doc")
                    .foregroundColor(Theme.accent)
            }
        }
        .listRowBackground(Color(.secondarySystemBackground))
    }

    // MARK: - Actions

    private func start() async {
        let sync = FolderSync(context: modelContext, fileSync: fileSync, bookmark: appState.chordsFolderBookmark)
        self.sync = sync
        await sync.scan()
    }

    private func handlePick(_ url: URL, mode: DocumentPicker.Mode) {
        switch mode {
        case .openFolder: chooseFolder(url)
        case .open: importSingle(url)
        case .export: break
        }
    }

    private func chooseFolder(_ url: URL) {
        guard let sync else { return }
        appState.chordsFolderBookmark = sync.choose(folder: url)
        appState.save()
        Task { await sync.scan() }
    }

    private func importSingle(_ url: URL) {
        Task {
            do {
                _ = try await FileSongImporter(context: modelContext, fileSync: fileSync).importSong(from: url)
                dismiss()
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}
