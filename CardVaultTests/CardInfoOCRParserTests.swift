import XCTest
@testable import CardVault

final class CardInfoOCRParserTests: XCTestCase {
    func testParsesPhysicalCreditCardFront() {
        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "CHINA CONSTRUCTION BANK", minX: 0.1, midY: 0.85),
            OCRTextBlock(text: "Platinum", minX: 0.1, midY: 0.78),
            OCRTextBlock(text: "6227", minX: 0.10, midY: 0.45),
            OCRTextBlock(text: "0012", minX: 0.30, midY: 0.45),
            OCRTextBlock(text: "3456", minX: 0.50, midY: 0.45),
            OCRTextBlock(text: "5820", minX: 0.70, midY: 0.45),
            OCRTextBlock(text: "VALID THRU 08/29", minX: 0.40, midY: 0.30),
            OCRTextBlock(text: "UnionPay", minX: 0.75, midY: 0.15)
        ]

        let draft = CardInfoOCRParser.parse(blocks: blocks)
        XCTAssertEqual(draft.bankName, "建设银行")
        XCTAssertEqual(draft.themePresetId, "ccb")
        XCTAssertEqual(draft.cardType, .credit)
        XCTAssertEqual(draft.network, .unionPay)
        XCTAssertEqual(draft.fullCardNumber, "6227001234565820")
        XCTAssertEqual(draft.lastFourDigits, "5820")
        XCTAssertEqual(draft.expiryDisplay, "08/29")
    }

    func testParsesUnionPayOrBankAppCardDetailScreenshot() {
        let blocks: [OCRTextBlock] = [
            OCRTextBlock(text: "招商银行 信用卡", minX: 0.1, midY: 0.85),
            OCRTextBlock(text: "6225 **** **** 8848", minX: 0.1, midY: 0.78),
            OCRTextBlock(text: "固定额度 ¥50,000.00", minX: 0.1, midY: 0.65),
            OCRTextBlock(text: "账单日 每月10日", minX: 0.1, midY: 0.58),
            OCRTextBlock(text: "还款日 每月28日", minX: 0.1, midY: 0.52)
        ]

        let draft = CardInfoOCRParser.parse(blocks: blocks)
        XCTAssertEqual(draft.bankName, "招商银行")
        XCTAssertEqual(draft.themePresetId, "cmb")
        XCTAssertEqual(draft.cardType, .credit)
        XCTAssertEqual(draft.lastFourDigits, "8848")
        XCTAssertEqual(draft.creditLimit, Decimal(50000))
        XCTAssertEqual(draft.billingDay, 10)
        XCTAssertEqual(draft.dueDay, 28)
    }
}
