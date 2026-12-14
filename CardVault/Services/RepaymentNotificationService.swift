import Foundation
import UserNotifications

final class RepaymentNotificationService {
    private static let idPrefix = "cardvault.repayment."

    static func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func rescheduleAll(cards: [BankCard], leadDays: Int, enabled: Bool) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let oldIds = pending.map(\.identifier).filter { $0.hasPrefix(idPrefix) }
        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        guard enabled else { return }

        let calendar = Calendar.current
        let now = Date()
        let clampedLead = min(max(leadDays, 0), 15)

        for card in cards where !card.isArchived && card.cardType == .credit {
            guard let billingDay = card.billingDay,
                  let nextDue = CreditCardCycleEngine.nextDueDate(
                    billingDay: billingDay,
                    dueDay: card.dueDay,
                    dueDaysAfterBilling: card.dueDaysAfterBilling,
                    from: now,
                    calendar: calendar
                  ),
                  let triggerDate = calendar.date(byAdding: .day, value: -clampedLead, to: nextDue) else {
                continue
            }

            let comps = calendar.dateComponents([.day], from: triggerDate)
            var fireComps = DateComponents()
            fireComps.day = comps.day
            fireComps.hour = 9
            fireComps.minute = 0

            let content = UNMutableNotificationContent()
            content.title = "信用卡还款提醒"
            content.body = "\(card.displayTitle)（尾号 \(card.lastFourDigits)）即将到期还款，请记得核对账单。"
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: fireComps, repeats: true)
            let req = UNNotificationRequest(
                identifier: "\(idPrefix)\(card.id.uuidString)",
                content: content,
                trigger: trigger
            )
            try? await center.add(req)
        }
    }
}
