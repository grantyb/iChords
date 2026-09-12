import SwiftUI
import SwiftData

@main
struct iChordsApp: App {
    let modelContainer: ModelContainer
    @State private var appState = AppState()
    @State private var fileSync = SongFileSync()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            modelContainer = try ModelContainer(
                for: Song.self, RecentSearch.self, ChordVersion.self,
                migrationPlan: iChordsMigrationPlan.self
            )
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .environment(appState)
                .environment(fileSync)
                .onAppear { fileSync.start(context: modelContainer.mainContext) }
        }
        .modelContainer(modelContainer)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { fileSync.refreshAll() }
        }
    }
}
