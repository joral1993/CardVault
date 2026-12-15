import SwiftData
import XCTest
@testable import CardVault

final class PerkRecommendationEngineTests: XCTestCase {
    @MainActor
    func testRecommendsOnlyForActiveMatchingBanksNetworksAndKeywords() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, CardReminder.self, configurations: config)
        let context = container.mainContext

        let abcCard = BankCard(bankName: "农业银行", cardName: "万事达昆明", cardType: .credit, network: .mastercard, lastFourDigits: "9578")
        let ccbCard = BankCard(bankName: "建设银行", cardName: "大山白", cardType: .credit, network: .unionPay, lastFourDigits: "5820")
        let archivedCMB = BankCard(bankName: "招商银行", cardName: "经典白", cardType: .credit, network: .unionPay, lastFourDigits: "8848", isArchived: true)
        [abcCard, ccbCard, archivedCMB].forEach { context.insert($0) }
        try context.save()

        let recs = PerkRecommendationEngine.recommendedTemplates(for: [abcCard, ccbCard, archivedCMB])
        let ids = Set(recs.map(\.id))

        XCTAssertTrue(ids.contains("abc_daily_cashback"))
        XCTAssertTrue(ids.contains("ccb_saturday"))
        XCTAssertTrue(ids.contains("ccb_dashanbai_perks"))
        XCTAssertTrue(ids.contains("mastercard_challenge"))
        XCTAssertTrue(ids.contains("unionpay_wujie"))
        // Archived CMB card must NOT trigger CMB recommendations
        XCTAssertFalse(ids.contains("cmb_wednesday"))
        XCTAssertFalse(ids.contains("cmb_classic_perks"))
        // No ICBC or Visa card -> must NOT recommend
        XCTAssertFalse(ids.contains("icbc_daily_draw"))
        XCTAssertFalse(ids.contains("visa_perks"))
    }
}
