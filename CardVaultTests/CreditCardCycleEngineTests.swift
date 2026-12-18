import SwiftData
import XCTest
@testable import CardVault

final class CreditCardCycleEngineTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        CreditCardCycleEngine.clampedDate(year: y, month: m, day: d, calendar: calendar)
    }

    func testInterestFreeDaysCrossYearWithFixedDueDay() {
        // Billing day 15, due day 5 of next month.
        // Swiping on Dec 16 lands on Jan 15 statement -> due Feb 5 (51 days).
        let days = CreditCardCycleEngine.interestFreeDays(
            billingDay: 15,
            dueDay: 5,
            dueDaysAfterBilling: nil,
            on: date(2026, 12, 16),
            calendar: calendar
        )
        XCTAssertEqual(days, 51)
    }

    func testInterestFreeDaysOnFebMonthEndClamping() {
        // Billing day 31, due days after billing 20.
        // On Feb 10, 2026 (non-leap year), Feb billing clamps to Feb 28 -> due Mar 20 (38 days).
        let days = CreditCardCycleEngine.interestFreeDays(
            billingDay: 31,
            dueDay: nil,
            dueDaysAfterBilling: 20,
            on: date(2026, 2, 10),
            calendar: calendar
        )
        XCTAssertEqual(days, 38)
        XCTAssertGreaterThanOrEqual(days, 0)
    }

    func testNextDueDateReturnsUpcomingDate() {
        let next = CreditCardCycleEngine.nextDueDate(
            billingDay: 10,
            dueDay: 28,
            dueDaysAfterBilling: nil,
            from: date(2026, 12, 14),
            calendar: calendar
        )
        XCTAssertEqual(next, date(2026, 12, 28))
    }

    func testNextBillingDateAndDaysUntilNextBillingHandlesSameDayAndNextMonth() {
        // On Dec 14: billing day 14 -> today (0 days); billing day 18 -> Dec 18 (4 days); billing day 5 -> Jan 5, 2027 (22 days)
        let today = date(2026, 12, 14)
        XCTAssertEqual(CreditCardCycleEngine.nextBillingDate(billingDay: 14, from: today, calendar: calendar), date(2026, 12, 14))
        XCTAssertEqual(CreditCardCycleEngine.daysUntilNextBilling(billingDay: 14, from: today, calendar: calendar), 0)

        XCTAssertEqual(CreditCardCycleEngine.nextBillingDate(billingDay: 18, from: today, calendar: calendar), date(2026, 12, 18))
        XCTAssertEqual(CreditCardCycleEngine.daysUntilNextBilling(billingDay: 18, from: today, calendar: calendar), 4)

        XCTAssertEqual(CreditCardCycleEngine.nextBillingDate(billingDay: 5, from: today, calendar: calendar), date(2027, 1, 5))
        XCTAssertEqual(CreditCardCycleEngine.daysUntilNextBilling(billingDay: 5, from: today, calendar: calendar), 22)
    }

    @MainActor
    func testAnnualFeeSwipeProgressRespectsRefundsAndSummarySwipeCount() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card = BankCard(bankName: "招商银行", cardName: "经典白", lastFourDigits: "8848")
        context.insert(card)
        let r1 = SpendingRecord(card: card, amount: 100, date: date(2026, 3, 1), merchant: "A", swipeCount: 1, isRefund: false)
        let r2 = SpendingRecord(card: card, amount: 50, date: date(2026, 4, 1), merchant: "退款", swipeCount: 0, isRefund: true)
        let r3 = SpendingRecord(card: card, amount: 2000, date: date(2026, 5, 1), merchant: "5月账单汇总", entrySource: .monthlySummary, swipeCount: 4, isRefund: false)
        let rOld = SpendingRecord(card: card, amount: 100, date: date(2025, 11, 1), merchant: "去年", swipeCount: 1, isRefund: false)
        [r1, r2, r3, rOld].forEach { context.insert($0) }
        try context.save()

        let progress = CreditCardCycleEngine.annualFeeSwipeProgress(
            records: [r1, r2, r3, rOld],
            cycleStartMonth: 1,
            targetSwipes: 6,
            on: date(2026, 12, 14),
            calendar: calendar
        )
        XCTAssertEqual(progress.completed, 5)
        XCTAssertEqual(progress.target, 6)
    }
}
