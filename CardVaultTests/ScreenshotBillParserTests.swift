import SwiftData
import XCTest
@testable import CardVault

final class ScreenshotBillParserTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        CreditCardCycleEngine.clampedDate(year: y, month: m, day: d, calendar: calendar)
    }

    @MainActor
    func testParsesMultiRowChineseBillAndFiltersNoiseAndMatchesActiveCardOnly() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let cmbActive = BankCard(bankName: "招商银行", cardName: "经典白", lastFourDigits: "8848", themePresetId: "cmb", isArchived: false)
        let icbcArchived = BankCard(bankName: "工商银行", cardName: "旧卡", lastFourDigits: "9999", themePresetId: "icbc", isArchived: true)
        context.insert(cmbActive)
        context.insert(icbcArchived)
        try context.save()

        let blocks: [OCRTextBlock] = [
            // Status bar & header noise
            OCRTextBlock(text: "15:09", minX: 0.05, midY: 0.96),
            OCRTextBlock(text: "招商银行信用卡 尾号8848", minX: 0.10, midY: 0.90),
            OCRTextBlock(text: "可用额度 50,000.00", minX: 0.10, midY: 0.85),
            OCRTextBlock(text: "当前余额 1,234.56", minX: 0.10, midY: 0.80),
            OCRTextBlock(text: "自动还款 5,000.00", minX: 0.10, midY: 0.77),
            OCRTextBlock(text: "12月 支出¥1,234.56", minX: 0.10, midY: 0.74),
            // Row 1: Starbucks spending with date on next line
            OCRTextBlock(text: "星巴克咖啡", minX: 0.08, midY: 0.70),
            OCRTextBlock(text: "-38.50", minX: 0.78, midY: 0.70),
            OCRTextBlock(text: "12-10 09:20", minX: 0.08, midY: 0.66),
            // Row 2: Refund
            OCRTextBlock(text: "京东商城退款", minX: 0.08, midY: 0.56),
            OCRTextBlock(text: "¥ +129.00", minX: 0.78, midY: 0.56),
            OCRTextBlock(text: "2026-12-11", minX: 0.08, midY: 0.52),
            // Row 3: Integer currency amount
            OCRTextBlock(text: "中国移动话费", minX: 0.08, midY: 0.42),
            OCRTextBlock(text: "¥100", minX: 0.78, midY: 0.42),
            OCRTextBlock(text: "2026-12-12", minX: 0.08, midY: 0.38)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [cmbActive, icbcArchived],
            existingRecords: [],
            referenceDate: date(2026, 12, 14),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 3)
        XCTAssertEqual(drafts[0].merchant, "星巴克咖啡")
        XCTAssertEqual(drafts[0].amount, Decimal(string: "38.50")!)
        XCTAssertEqual(drafts[0].category, .dining)
        XCTAssertFalse(drafts[0].isRefund)
        XCTAssertEqual(drafts[0].suggestedCardId, cmbActive.id)
        XCTAssertTrue(calendar.isDate(drafts[0].date, inSameDayAs: date(2026, 12, 10)))

        XCTAssertEqual(drafts[1].amount, Decimal(string: "129.00")!)
        XCTAssertTrue(drafts[1].isRefund)
        XCTAssertTrue(calendar.isDate(drafts[1].date, inSameDayAs: date(2026, 12, 11)))

        XCTAssertEqual(drafts[2].amount, Decimal(100))
        XCTAssertEqual(drafts[2].category, .utilities)
        XCTAssertFalse(drafts[2].isRefund)
    }

    @MainActor
    func testFlagsDuplicateTransactionAndUnchecksByDefault() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card = BankCard(bankName: "招商银行", cardName: "经典白", lastFourDigits: "8848", themePresetId: "cmb")
        context.insert(card)
        let existing = SpendingRecord(card: card, amount: Decimal(string: "38.50")!, date: date(2026, 12, 10), merchant: "星巴克")
        context.insert(existing)
        try context.save()

        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "招行 尾号8848", minX: 0.1, midY: 0.90),
            OCRTextBlock(text: "星巴克", minX: 0.1, midY: 0.70),
            OCRTextBlock(text: "-38.50", minX: 0.8, midY: 0.70),
            OCRTextBlock(text: "2026-12-10", minX: 0.1, midY: 0.66)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [card],
            existingRecords: [existing],
            referenceDate: date(2026, 12, 14),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 1)
        XCTAssertTrue(drafts[0].isPossibleDuplicate)
        XCTAssertFalse(drafts[0].isSelected)
    }

    @MainActor
    func testArchivedCardIsNotAutoMatched() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let archived = BankCard(bankName: "工商银行", cardName: "旧卡", lastFourDigits: "9999", themePresetId: "icbc", isArchived: true)
        context.insert(archived)
        try context.save()

        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "工商银行 尾号9999", minX: 0.1, midY: 0.90),
            OCRTextBlock(text: "滴滴出行", minX: 0.1, midY: 0.70),
            OCRTextBlock(text: "-25.00", minX: 0.8, midY: 0.70)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [archived],
            existingRecords: [],
            referenceDate: date(2026, 12, 14),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 1)
        XCTAssertNil(drafts[0].suggestedCardId)
    }
}
