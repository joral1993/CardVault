import SwiftData
import XCTest
@testable import CardVault

final class SpendingStatsEngineTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        CreditCardCycleEngine.clampedDate(year: y, month: m, day: d, calendar: calendar)
    }

    @MainActor
    func testMonthlyTotalsSumItemizedAndSummaryAndDeductRefundsAndKeepArchivedCards() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let activeCard = BankCard(bankName: "招商银行", cardName: "经典白", lastFourDigits: "8848", isArchived: false)
        let archivedCard = BankCard(bankName: "建设银行", cardName: "大山白", lastFourDigits: "1234", isArchived: true)
        context.insert(activeCard)
        context.insert(archivedCard)

        let r1 = SpendingRecord(card: activeCard, amount: Decimal(string: "120.50")!, date: date(2026, 12, 2), merchant: "星巴克")
        let r2 = SpendingRecord(card: activeCard, amount: Decimal(string: "20.50")!, date: date(2026, 12, 3), merchant: "退款", transactionType: .refund)
        let rRepay = SpendingRecord(card: activeCard, amount: Decimal(string: "5000.00")!, date: date(2026, 12, 4), merchant: "自动还款", transactionType: .repayment)
        let r3 = SpendingRecord(card: activeCard, amount: Decimal(string: "500.00")!, date: date(2026, 12, 10), merchant: "12月补录汇总", entrySource: .monthlySummary, swipeCount: 3)
        let rArchived = SpendingRecord(card: archivedCard, amount: Decimal(string: "300.00")!, date: date(2026, 12, 5), merchant: "超市")
        let rOtherMonth = SpendingRecord(card: activeCard, amount: Decimal(string: "999.00")!, date: date(2026, 11, 28), merchant: "上月")
        [r1, r2, rRepay, r3, rArchived, rOtherMonth].forEach { context.insert($0) }
        try context.save()

        let totals = SpendingStatsEngine.monthlyCardTotals(
            cards: [activeCard, archivedCard],
            records: [r1, r2, rRepay, r3, rArchived, rOtherMonth],
            year: 2026,
            month: 12,
            calendar: calendar
        )

        XCTAssertEqual(totals.count, 2)
        XCTAssertEqual(totals[0].card.id, activeCard.id)
        XCTAssertEqual(totals[0].expenseTotal, Decimal(string: "620.50")!)
        XCTAssertEqual(totals[0].refundTotal, Decimal(string: "20.50")!)
        XCTAssertEqual(totals[0].netSpendingTotal, Decimal(string: "600.00")!)
        XCTAssertEqual(totals[0].incomeTotal, Decimal(string: "5020.50")!)
        XCTAssertEqual(
            SpendingStatsEngine.monthlyNetSpending(
                for: activeCard,
                records: [r1, r2, rRepay, r3, rArchived, rOtherMonth],
                year: 2026,
                month: 12,
                calendar: calendar
            ),
            Decimal(string: "600.00")!
        )
        XCTAssertEqual(totals[1].card.id, archivedCard.id)
        XCTAssertEqual(totals[1].expenseTotal, Decimal(string: "300.00")!)
        XCTAssertEqual(totals[1].netSpendingTotal, Decimal(string: "300.00")!)
        XCTAssertEqual(totals[1].incomeTotal, Decimal.zero)
    }

    @MainActor
    func testSixMonthTrendReturnsSixOrderedPoints() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card = BankCard(bankName: "工商银行", cardName: "环球旅", lastFourDigits: "5678")
        context.insert(card)
        let rDec = SpendingRecord(card: card, amount: 200, date: date(2026, 12, 10), merchant: "餐饮")
        let rOct = SpendingRecord(card: card, amount: 150, date: date(2026, 10, 5), merchant: "购物")
        context.insert(rDec)
        context.insert(rOct)
        try context.save()

        let trend = SpendingStatsEngine.sixMonthTrend(
            records: [rDec, rOct],
            endingYear: 2026,
            endingMonth: 12,
            calendar: calendar
        )
        XCTAssertEqual(trend.count, 6)
        XCTAssertEqual(trend.last?.month, 12)
        XCTAssertEqual(trend.last?.totalAmount, 200)
        XCTAssertEqual(trend[3].month, 10)
        XCTAssertEqual(trend[3].totalAmount, 150)
    }

    @MainActor
    func testRecordDisplayOrderingDefaultsToDateDescAndPlacesNewlyImportedOnTop() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card = BankCard(bankName: "工商银行", cardName: "苏州中心联名卡", lastFourDigits: "8648")
        context.insert(card)
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_100)

        let olderDate = SpendingRecord(card: card, amount: 10, date: date(2026, 12, 1), merchant: "旧日期", createdAt: t1)
        let sameDayOldImport = SpendingRecord(card: card, amount: 20, date: date(2026, 12, 4), merchant: "同日旧导入", createdAt: t1)
        let sameDayNewImport = SpendingRecord(card: card, amount: 30, date: date(2026, 12, 4), merchant: "同日新导入", createdAt: t2)
        [olderDate, sameDayOldImport, sameDayNewImport].forEach { context.insert($0) }
        try context.save()

        let defaultSorted = [olderDate, sameDayOldImport, sameDayNewImport].sorted(by: SpendingRecord.compareDisplayOrder)
        XCTAssertEqual(defaultSorted.map(\.merchant), ["同日新导入", "同日旧导入", "旧日期"])

        olderDate.sortOrder = 0
        sameDayOldImport.sortOrder = 1
        sameDayNewImport.sortOrder = nil
        let afterManualSorted = [olderDate, sameDayOldImport, sameDayNewImport].sorted(by: SpendingRecord.compareDisplayOrder)
        XCTAssertEqual(afterManualSorted.map(\.merchant), ["同日新导入", "旧日期", "同日旧导入"])
    }
}
