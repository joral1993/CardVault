import BackgroundTasks
import Foundation
import SwiftData

final class DailyBackgroundSyncManager {
    static let shared = DailyBackgroundSyncManager()
    static let taskIdentifier = "com.personal.cardvault.dailySync"

    private var hasRegistered = false

    func register(modelContainer: ModelContainer) {
        guard !hasRegistered else { return }
        hasRegistered = true

        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleAppRefresh(task: refreshTask, modelContainer: modelContainer)
        }
    }

    func scheduleNextRefresh() {
        let backupEnabled = AutoBackupService.shared.isEnabled
        let feedEnabled = UserDefaults.standard.bool(forKey: PerkFeedService.feedEnabledKey)
        guard backupEnabled || feedEnabled else { return }

        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        if backupEnabled {
            let nextBackup = AutoBackupService.nextScheduledDate(
                hour: AutoBackupService.shared.scheduledHour,
                minute: AutoBackupService.shared.scheduledMinute
            )
            request.earliestBeginDate = nextBackup
        } else {
            request.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        }
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    func runDailyTasks(
        cards: [BankCard],
        reminders: [CardReminder] = [],
        forceBackup: Bool = false,
        forceFeedSync: Bool = false
    ) async -> (didBackup: Bool, feedResult: PerkFeedSyncResult?) {
        var didBackup = false
        if forceBackup || AutoBackupService.shared.shouldRunBackup() {
            if let _ = try? AutoBackupService.shared.performBackupIfNeeded(cards: cards, reminders: reminders, force: forceBackup) {
                didBackup = true
            }
        }

        var feedResult: PerkFeedSyncResult? = nil
        let feedEnabled = UserDefaults.standard.bool(forKey: PerkFeedService.feedEnabledKey)
        if forceFeedSync || shouldAutoSyncFeed(enabled: feedEnabled) {
            feedResult = await PerkFeedService.shared.syncAllEnabledSources(
                cards: cards,
                notifyNewMatches: true
            )
        }

        return (didBackup, feedResult)
    }

    private func shouldAutoSyncFeed(enabled: Bool) -> Bool {
        guard enabled else { return false }
        guard let last = PerkFeedService.shared.lastSyncDate else { return true }
        return Date().timeIntervalSince(last) >= 6 * 3600
    }

    private func handleAppRefresh(task: BGAppRefreshTask, modelContainer: ModelContainer) {
        scheduleNextRefresh()

        let workTask = Task { @MainActor in
            let context = modelContainer.mainContext
            let cards = (try? context.fetch(FetchDescriptor<BankCard>())) ?? []
            let reminders = (try? context.fetch(FetchDescriptor<CardReminder>())) ?? []
            _ = await runDailyTasks(cards: cards, reminders: reminders, forceBackup: false, forceFeedSync: false)
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            workTask.cancel()
        }
    }
}
