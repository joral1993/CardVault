import SwiftData
import XCTest
@testable import CardVault

final class PerkFeedAndAutoBackupTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }

    func testParsesRSSFeedExtractsAlipayUnionPayBankAndCityAndFiltersIrrelevant() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>优惠线报</title>
            <item>
              <title>农行苏州城市专区：支付宝信用卡还款满1000立减8元</title>
              <description>苏州地区农业银行储蓄卡在支付宝还款立减，每日10点开抢</description>
              <link>https://example.com/deal/1</link>
              <pubDate>Thu, 17 Dec 2026 08:00:00 +0800</pubDate>
            </item>
            <item>
              <title>云闪付长沙本地消费券满50减15</title>
              <description>长沙云闪付62VIP叠加立减</description>
              <link>https://example.com/deal/2</link>
            </item>
            <item>
              <title>某品牌抽纸24包特价19.9元</title>
              <description>日常家居用品促销</description>
              <link>https://example.com/deal/3</link>
            </item>
          </channel>
        </rss>
        """
        let items = PerkFeedService.parseRSSFeed(data: Data(xml.utf8), sourceName: "什么值得买")
        XCTAssertEqual(items.count, 2)

        XCTAssertTrue(items[0].bankNames.contains("农业银行"))
        XCTAssertTrue(items[0].parsedChannels.contains(.alipay))
        XCTAssertTrue(items[0].parsedChannels.contains(.city))
        XCTAssertTrue(items[0].cities.contains("苏州"))

        XCTAssertTrue(items[1].parsedChannels.contains(.unionpay))
        XCTAssertTrue(items[1].cities.contains("长沙"))
    }

    @MainActor
    func testFilterItemsRanksUserBanksAndPreferredCitiesFirst() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext

        let abc = BankCard(bankName: "农业银行", cardName: "万事达昆明", lastFourDigits: "9578")
        context.insert(abc)
        try context.save()

        let generic = RemotePerkItem(
            id: "1", title: "广发周五5折", summary: "广发银行活动",
            bankNames: ["广发银行"], channels: ["bank"], cities: [],
            sourceName: "精选", linkURL: nil, publishedAt: Date(),
            scheduleType: "weekly", weekday: 6, dayOfMonth: 1, hour: 10, minute: 0
        )
        let matched = RemotePerkItem(
            id: "2", title: "农行昆明本地专区支付宝立减", summary: "昆明地区农业银行支付宝消费立减",
            bankNames: ["农业银行"], channels: ["alipay", "city", "bank"], cities: ["昆明"],
            sourceName: "精选", linkURL: nil, publishedAt: Date().addingTimeInterval(-3600),
            scheduleType: "monthly", weekday: 6, dayOfMonth: 1, hour: 10, minute: 0
        )

        let ranked = PerkFeedService.filterItems(
            [generic, matched],
            cards: [abc],
            preferredCities: ["昆明"],
            channelFilter: nil,
            onlyMyBanks: false
        )
        XCTAssertEqual(ranked.first?.id, "2")

        let onlyMine = PerkFeedService.filterItems(
            [generic, matched],
            cards: [abc],
            preferredCities: ["昆明"],
            channelFilter: nil,
            onlyMyBanks: true
        )
        XCTAssertEqual(onlyMine.map(\.id), ["2"])
    }

    @MainActor
    func testAutoBackupRunsAfter6AMOncePerDayAndWritesFile() throws {
        let suiteName = "AutoBackupTest_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("autobackup_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = AutoBackupService(baseDirectory: tempDir, defaults: defaults, maxRetainedFiles: 3)
        service.isEnabled = true
        service.scheduledHour = 6
        service.scheduledMinute = 0

        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
        let context = container.mainContext
        let card = BankCard(bankName: "农业银行", cardName: "精粹白", lastFourDigits: "9578")
        context.insert(card)
        try context.save()

        var comps = DateComponents(year: 2026, month: 12, day: 17, hour: 5, minute: 59)
        let before6AM = calendar.date(from: comps)!
        XCTAssertFalse(service.shouldRunBackup(now: before6AM, calendar: calendar))

        comps.hour = 6; comps.minute = 0
        let at6AM = calendar.date(from: comps)!
        XCTAssertTrue(service.shouldRunBackup(now: at6AM, calendar: calendar))

        let savedURL = try service.performBackupIfNeeded(
            cards: [card],
            force: false,
            now: at6AM,
            calendar: calendar,
            secretStore: InMemorySecretStore(),
            faceStorage: CardFaceStorage(baseDirectory: tempDir)
        )
        XCTAssertNotNil(savedURL)
        XCTAssertEqual(service.listLocalBackups().count, 1)

        // Same day at 09:00 must NOT run again
        comps.hour = 9; comps.minute = 0
        let laterSameDay = calendar.date(from: comps)!
        XCTAssertFalse(service.shouldRunBackup(now: laterSameDay, calendar: calendar))
    }
}
