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

    static func rescheduleFromDefaults(cards: [BankCard]) async {
        let enabled = UserDefaults.standard.bool(forKey: "repaymentReminderEnabled")
        let leadDays = UserDefaults.standard.object(forKey: "repaymentReminderLeadDays") as? Int ?? 3
        await rescheduleAll(cards: cards, leadDays: leadDays, enabled: enabled)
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
        let startToday = calendar.startOfDay(for: now)
        let clampedLead = min(max(leadDays, 0), 15)
        let nowComps = calendar.dateComponents([.year, .month], from: startToday)
        guard let y = nowComps.year, let m = nowComps.month else { return }

        for card in cards where !card.isArchived && card.cardType == .credit {
            guard let billingDay = card.billingDay else { continue }

            // Schedule exact non-repeating triggers for the next 3 upcoming billing cycles
            var scheduled = 0
            for offset in -1...3 where scheduled < 3 {
                let ym = CreditCardCycleEngine.addMonths(offset, to: (y, m))
                let stmt = CreditCardCycleEngine.clampedDate(year: ym.year, month: ym.month, day: billingDay, calendar: calendar)
                guard let dueDate = CreditCardCycleEngine.dueDate(
                    forStatementOn: stmt,
                    billingDay: billingDay,
                    dueDay: card.dueDay,
                    dueDaysAfterBilling: card.dueDaysAfterBilling,
                    calendar: calendar
                ),
                dueDate >= startToday,
                let triggerDate = calendar.date(byAdding: .day, value: -clampedLead, to: dueDate) else {
                    continue
                }

                let fireDay = max(startToday, triggerDate)
                let comps = calendar.dateComponents([.year, .month, .day], from: fireDay)
                var fireComps = DateComponents()
                fireComps.year = comps.year
                fireComps.month = comps.month
                fireComps.day = comps.day
                fireComps.hour = 9
                fireComps.minute = 0

                let content = UNMutableNotificationContent()
                content.title = "信用卡还款提醒"
                content.body = "\(card.displayTitle)（尾号 \(card.lastFourDigits)）将于 \(dueDate.formatted(date: .abbreviated, time: .omitted)) 到期还款。"
                content.sound = .default

                let trigger = UNCalendarNotificationTrigger(dateMatching: fireComps, repeats: false)
                let req = UNNotificationRequest(
                    identifier: "\(idPrefix)\(card.id.uuidString).\(scheduled)",
                    content: content,
                    trigger: trigger
                )
                try? await center.add(req)
                scheduled += 1
            }
        }
    }
}
