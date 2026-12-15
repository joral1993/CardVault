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
            // Row 0: Repayment (should be parsed as positive repayment)
            OCRTextBlock(text: "自动还款", minX: 0.08, midY: 0.77),
            OCRTextBlock(text: "+5,000.00", minX: 0.78, midY: 0.77),
            OCRTextBlock(text: "12月 支出¥1,234.56", minX: 0.10, midY: 0.74),
            // Row 1: Starbucks spending with icon artifact & date on next line
            OCRTextBlock(text: "©", minX: 0.02, midY: 0.70),
            OCRTextBlock(text: "星巴克咖啡 交易成功 >", minX: 0.08, midY: 0.70),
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

        XCTAssertEqual(drafts.count, 4)
        XCTAssertEqual(drafts[0].merchant, "自动还款")
        XCTAssertEqual(drafts[0].amount, Decimal(5000))
        XCTAssertEqual(drafts[0].transactionType, .repayment)
        XCTAssertTrue(drafts[0].transactionType.isPositive)

        XCTAssertEqual(drafts[1].merchant, "星巴克咖啡")
        XCTAssertEqual(drafts[1].amount, Decimal(string: "38.50")!)
        XCTAssertEqual(drafts[1].category, .dining)
        XCTAssertEqual(drafts[1].transactionType, .expense)
        XCTAssertEqual(drafts[1].suggestedCardId, cmbActive.id)
        XCTAssertTrue(calendar.isDate(drafts[1].date, inSameDayAs: date(2026, 12, 10)))
        XCTAssertEqual(calendar.component(.hour, from: drafts[1].date), 9)
        XCTAssertEqual(calendar.component(.minute, from: drafts[1].date), 20)

        XCTAssertEqual(drafts[2].amount, Decimal(string: "129.00")!)
        XCTAssertEqual(drafts[2].transactionType, .refund)
        XCTAssertTrue(drafts[2].transactionType.isPositive)
        XCTAssertTrue(calendar.isDate(drafts[2].date, inSameDayAs: date(2026, 12, 11)))

        XCTAssertEqual(drafts[3].amount, Decimal(100))
        XCTAssertEqual(drafts[3].category, .utilities)
        XCTAssertEqual(drafts[3].transactionType, .expense)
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
        XCTAssertTrue(drafts[0].isSelected)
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

    @MainActor
    func testParsesYearMonthHeaderWithDayOnlyPillsAndIconBadge() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card = BankCard(bankName: "中国银行", cardName: "高端卡", lastFourDigits: "9578", themePresetId: "boc")
        context.insert(card)
        try context.save()

        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "2026-12", minX: 0.05, midY: 0.86),
            OCRTextBlock(text: "信用卡(9578)", minX: 0.25, midY: 0.86),
            OCRTextBlock(text: "08日", minX: 0.05, midY: 0.72),
            OCRTextBlock(text: "湖南高端卡返现...", minX: 0.10, midY: 0.66),
            OCRTextBlock(text: "+ ¥ 16.76 >", minX: 0.72, midY: 0.66),
            OCRTextBlock(text: "信用卡9578 10:41", minX: 0.10, midY: 0.62),
            OCRTextBlock(text: "付", minX: 0.04, midY: 0.56),
            OCRTextBlock(text: "晨光文具", minX: 0.10, midY: 0.56),
            OCRTextBlock(text: "－ ¥ 666.00 >", minX: 0.72, midY: 0.56),
            OCRTextBlock(text: "信用卡9578 10:41", minX: 0.10, midY: 0.52),
            // Case where amount is vertically centered between merchant row (above) and card-tail row (below)
            OCRTextBlock(text: "04日", minX: 0.05, midY: 0.46),
            OCRTextBlock(text: "付", minX: 0.04, midY: 0.41),
            OCRTextBlock(text: "一个达不刘", minX: 0.10, midY: 0.41),
            OCRTextBlock(text: "－ ¥ 666.00 >", minX: 0.72, midY: 0.385),
            OCRTextBlock(text: "信用卡9578 16:13", minX: 0.10, midY: 0.37)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [card],
            existingRecords: [],
            referenceDate: date(2026, 12, 14),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 3)

        XCTAssertEqual(drafts[0].merchant, "湖南高端卡返现")
        XCTAssertEqual(drafts[0].amount, Decimal(string: "16.76")!)
        XCTAssertEqual(drafts[0].transactionType, .refund)
        XCTAssertEqual(calendar.component(.year, from: drafts[0].date), 2026)
        XCTAssertEqual(calendar.component(.month, from: drafts[0].date), 12)
        XCTAssertEqual(calendar.component(.day, from: drafts[0].date), 8)
        XCTAssertEqual(calendar.component(.hour, from: drafts[0].date), 10)
        XCTAssertEqual(calendar.component(.minute, from: drafts[0].date), 41)

        XCTAssertEqual(drafts[1].merchant, "晨光文具")
        XCTAssertEqual(drafts[1].amount, Decimal(666))
        XCTAssertEqual(drafts[1].transactionType, .expense)
        XCTAssertEqual(calendar.component(.day, from: drafts[1].date), 8)

        XCTAssertEqual(drafts[2].merchant, "一个达不刘")
        XCTAssertEqual(calendar.component(.day, from: drafts[2].date), 4)
        XCTAssertEqual(calendar.component(.hour, from: drafts[2].date), 16)
        XCTAssertEqual(calendar.component(.minute, from: drafts[2].date), 13)
        XCTAssertEqual(drafts[2].suggestedCardId, card.id)
    }

    @MainActor
    func testForcedCardIdOverridesAutoMatching() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let card1 = BankCard(bankName: "农业银行", cardName: "卡1", lastFourDigits: "1111", themePresetId: "abc")
        let card2 = BankCard(bankName: "农业银行", cardName: "卡2", lastFourDigits: "9578", themePresetId: "abc")
        context.insert(card1)
        context.insert(card2)
        try context.save()

        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "农业银行 信用卡9578", minX: 0.1, midY: 0.85),
            OCRTextBlock(text: "晨光文具", minX: 0.1, midY: 0.70),
            OCRTextBlock(text: "-66.00", minX: 0.78, midY: 0.70)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [card1, card2],
            existingRecords: [],
            forcedCardId: card1.id,
            referenceDate: date(2026, 12, 14),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].suggestedCardId, card1.id)
    }

    @MainActor
    func testParsesICBCThreeLineBillFormatWithoutRowShift() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let icbc = BankCard(bankName: "工商银行", cardName: "苏州中心联名卡", lastFourDigits: "8648", themePresetId: "icbc")
        context.insert(icbc)
        try context.save()

        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "账单查询", minX: 0.42, midY: 0.91),
            // Item 1
            OCRTextBlock(text: "2026-12-04", minX: 0.08, midY: 0.85),
            OCRTextBlock(text: "-70.00", minX: 0.78, midY: 0.85),
            OCRTextBlock(text: "尾号8648", minX: 0.08, midY: 0.82),
            OCRTextBlock(text: "人民币", minX: 0.82, midY: 0.82),
            OCRTextBlock(text: "美团支付-美团特约商户", minX: 0.08, midY: 0.79),
            OCRTextBlock(text: "消费", minX: 0.85, midY: 0.79),
            // Item 2
            OCRTextBlock(text: "2026-12-04", minX: 0.08, midY: 0.72),
            OCRTextBlock(text: "+25.00", minX: 0.78, midY: 0.72),
            OCRTextBlock(text: "尾号8648", minX: 0.08, midY: 0.69),
            OCRTextBlock(text: "人民币", minX: 0.82, midY: 0.69),
            OCRTextBlock(text: "刷卡金入账-11月消费达...", minX: 0.08, midY: 0.66),
            OCRTextBlock(text: "刷卡金", minX: 0.82, midY: 0.66),
            // Item 3
            OCRTextBlock(text: "2026-12-04", minX: 0.08, midY: 0.59),
            OCRTextBlock(text: "-471.08", minX: 0.76, midY: 0.59),
            OCRTextBlock(text: "尾号8648", minX: 0.08, midY: 0.56),
            OCRTextBlock(text: "人民币", minX: 0.82, midY: 0.56),
            OCRTextBlock(text: "上海秋实企业管理有限公司", minX: 0.08, midY: 0.53),
            OCRTextBlock(text: "跨行消费", minX: 0.80, midY: 0.53)
        ]

        let drafts = ScreenshotBillParser.parse(
            blocks: blocks,
            cards: [icbc],
            existingRecords: [],
            referenceDate: date(2026, 12, 15),
            calendar: calendar
        )

        XCTAssertEqual(drafts.count, 3)
        XCTAssertEqual(drafts[0].merchant, "美团支付-美团特约商户")
        XCTAssertEqual(drafts[0].amount, Decimal(70))
        XCTAssertEqual(drafts[0].transactionType, .expense)

        XCTAssertEqual(drafts[1].merchant, "刷卡金入账-11月消费达")
        XCTAssertEqual(drafts[1].amount, Decimal(25))
        XCTAssertEqual(drafts[1].transactionType, .income)

        XCTAssertEqual(drafts[2].merchant, "上海秋实企业管理有限公司")
        XCTAssertEqual(drafts[2].amount, Decimal(string: "471.08")!)
        XCTAssertEqual(drafts[2].transactionType, .expense)
    }
}
