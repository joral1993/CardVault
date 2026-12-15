import SwiftData
import SwiftUI

@main
struct CardVaultApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(for: [BankCard.self, SpendingRecord.self, CardReminder.self])
    }
}
