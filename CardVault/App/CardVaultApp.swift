import SwiftData
import SwiftUI

@main
struct CardVaultApp: App {
    let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try ModelContainer(for: BankCard.self, SpendingRecord.self, CardReminder.self)
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
        DailyBackgroundSyncManager.shared.register(modelContainer: modelContainer)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(modelContainer)
    }
}
