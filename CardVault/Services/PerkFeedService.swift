import Foundation
import UserNotifications

enum PerkChannel: String, Codable, CaseIterable, Identifiable {
    case alipay
    case unionpay
    case bank
    case city
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .alipay: return "支付宝"
        case .unionpay: return "云闪付"
        case .bank: return "银行立减"
        case .city: return "城市专区"
        case .other: return "综合"
        }
    }
}

enum PerkFeedSourceKind: String, Codable, CaseIterable, Identifiable {
    case json
    case rss

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .json: return "标准 JSON 源"
        case .rss: return "RSS 订阅源"
        }
    }
}

struct PerkFeedSource: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var urlString: String
    var kind: PerkFeedSourceKind
    var isEnabled: Bool
}

struct RemotePerkItem: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let summary: String
    let bankNames: [String]
    let channels: [String]
    let cities: [String]
    let sourceName: String
    let linkURL: String?
    let publishedAt: Date?
    let scheduleType: String?
    let weekday: Int?
    let dayOfMonth: Int?
    let hour: Int?
    let minute: Int?

    var parsedChannels: [PerkChannel] {
        channels.compactMap(PerkChannel.init(rawValue:))
    }

    var resolvedScheduleType: ReminderScheduleType {
        scheduleType.flatMap(ReminderScheduleType.init(rawValue:)) ?? .once
    }
}

struct PerkFeedPayload: Codable {
    let version: Int?
    let updatedAt: Date?
    let items: [RemotePerkItem]
}

struct PerkFeedSyncResult {
    let totalItems: Int
    let newItemsCount: Int
    let matchedNewItems: [RemotePerkItem]
    let succeededSources: Int
    let failedSources: Int
}

final class PerkFeedService {
    static let shared = PerkFeedService()

    static let defaultSourcesKey = "perkFeedSourcesJSON"
    static let lastSyncKey = "perkFeedLastSyncTimestamp"
    static let seenIdsKey = "perkFeedSeenItemIds"
    static let preferredCitiesKey = "perkFeedPreferredCities"
    static let feedEnabledKey = "perkFeedAutoSyncEnabled"

    static let defaultSources: [PerkFeedSource] = [
        PerkFeedSource(
            id: "cardvault_github_feed",
            name: "CardVault 每日聚合源 (精选+飞客+值得买)",
            urlString: "https://cdn.jsdelivr.net/gh/joral1993/CardVault@main/feeds/perks-feed.json",
            kind: .json,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "flyert_creditcard_rss",
            name: "飞客茶馆 · 信用卡优惠 (RSSHub)",
            urlString: "https://rsshub.app/flyert/preferential/creditcard",
            kind: .rss,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "smzdm_lijian_rss",
            name: "什么值得买 · 银行/支付宝立减 (RSSHub)",
            urlString: "https://rsshub.app/smzdm/keyword/%E7%AB%8B%E5%87%8F",
            kind: .rss,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "xhs_perks_rss",
            name: "小红书 · 信用卡与支付立减 (RSSHub)",
            urlString: "https://rsshub.app/xiaohongshu/search/%E4%BF%A1%E7%94%A8%E5%8D%A1%E7%AB%8B%E5%87%8F",
            kind: .rss,
            isEnabled: true
        )
    ]

    static let recommendedPresets: [PerkFeedSource] = [
        PerkFeedSource(
            id: "flyert_creditcard_rss",
            name: "飞客茶馆 · 信用卡优惠 (RSSHub)",
            urlString: "https://rsshub.app/flyert/preferential/creditcard",
            kind: .rss,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "xhs_perks_rss",
            name: "小红书 · 信用卡与支付立减 (RSSHub)",
            urlString: "https://rsshub.app/xiaohongshu/search/%E4%BF%A1%E7%94%A8%E5%8D%A1%E7%AB%8B%E5%87%8F",
            kind: .rss,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "xhs_alipay_rss",
            name: "小红书 · 支付宝/云闪付还款立减 (RSSHub)",
            urlString: "https://rsshub.app/xiaohongshu/search/%E6%94%AF%E4%BB%98%E5%AE%9D%E8%BF%98%E6%AC%BE%E7%AB%8B%E5%87%8F",
            kind: .rss,
            isEnabled: true
        ),
        PerkFeedSource(
            id: "smzdm_lijian_rss",
            name: "什么值得买 · 银行/支付宝立减 (RSSHub)",
            urlString: "https://rsshub.app/smzdm/keyword/%E7%AB%8B%E5%87%8F",
            kind: .rss,
            isEnabled: true
        )
    ]

    private static let rssHubFallbackHosts: [String] = [
        "https://rsshub.app",
        "https://rsshub.rssforever.com",
        "https://hub.slarker.me"
    ]

    private static let defaultFeedFallbackURLs: [String] = [
        "https://cdn.jsdelivr.net/gh/joral1993/CardVault@main/feeds/perks-feed.json",
        "https://fastly.jsdelivr.net/gh/joral1993/CardVault@main/feeds/perks-feed.json",
        "https://raw.githubusercontent.com/joral1993/CardVault/main/feeds/perks-feed.json"
    ]

    static let builtInFallbackItems: [RemotePerkItem] = [
        RemotePerkItem(
            id: "curated_alipay_repay_daily",
            title: "支付宝 · 区域银行卡信用卡还款立减",
            summary: "支付宝搜「信用卡还款」领区域银行卡还款立减券（多地区农行/工行/建行/交行/中行储蓄卡还款满减 2~15 元），每日 0 点/10 点刷新名额。",
            bankNames: ["农业银行", "工商银行", "建设银行", "交通银行", "中国银行"],
            channels: ["alipay", "city", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "monthly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 9,
            minute: 58
        ),
        RemotePerkItem(
            id: "curated_alipay_pay_discount",
            title: "支付宝 · 银行卡消费 / 碰一下 / 收款立减",
            summary: "支付宝搜「银行卡优惠」查看各行消费立减与收款码/碰一下随机立减（含储蓄卡与信用卡叠加券），付款前先领券再支付。",
            bankNames: [],
            channels: ["alipay", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "weekly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 9,
            minute: 55
        ),
        RemotePerkItem(
            id: "curated_unionpay_local_coupon",
            title: "云闪付 · 银行卡立减 & 城市区域消费券",
            summary: "云闪付 App → 首页「本地精彩 / 政府消费券 / U惠」领取本市银行卡满减券与 62VIP 月度回血券，支持叠加多张银行卡。",
            bankNames: [],
            channels: ["unionpay", "city", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "weekly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 9,
            minute: 58
        ),
        RemotePerkItem(
            id: "curated_abc_city_zone",
            title: "农业银行 · 城市本地专区（掌银热门活动）",
            summary: "打开农行掌银 → 切换持卡城市 → 信用卡/本地优惠专区，查看各城市专属高端卡返现、本地商超加油立减、数币红包与区域达标礼。",
            bankNames: ["农业银行"],
            channels: ["bank", "city"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "monthly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 10,
            minute: 0
        ),
        RemotePerkItem(
            id: "curated_abc_alipay_unionpay",
            title: "农业银行 · 天天返现 / 支付宝与云闪付立减",
            summary: "农行掌银信用卡频道领「天天返现 / 浓情相伴」报名，搭配支付宝/云闪付支付满减，单笔达标返现直接入账。",
            bankNames: ["农业银行"],
            channels: ["alipay", "unionpay", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "monthly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 9,
            minute: 58
        ),
        RemotePerkItem(
            id: "curated_icbc_aigou_cashback",
            title: "工商银行 · 爱购立减 & 刷卡金天天抽",
            summary: "工银e生活 / 工行微信公号参与「爱购消费季」「刷卡金天天抽」，支付宝/微信/云闪付渠道消费自动抵扣刷卡金。",
            bankNames: ["工商银行"],
            channels: ["alipay", "unionpay", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "weekly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 10,
            minute: 0
        ),
        RemotePerkItem(
            id: "curated_ccb_city_life",
            title: "建设银行 · 建行生活城市专区 & 支付宝/龙支付立减",
            summary: "建行生活 App 领所在城市餐饮商超满减券，搭配支付宝/微信支付建行信用卡立减金与周六生活惠。",
            bankNames: ["建设银行"],
            channels: ["alipay", "bank", "city"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "weekly",
            weekday: 7,
            dayOfMonth: 1,
            hour: 9,
            minute: 58
        ),
        RemotePerkItem(
            id: "curated_cmb_bocom_citic_alipay",
            title: "招行 / 交行 / 中信 · 支付宝 & 云闪付周促立减",
            summary: "每周三（招行）、每周五（交行最红星期五）、中信9分享兑及各行支付宝/云闪付满减券集中开抢。",
            bankNames: ["招商银行", "交通银行", "中信银行"],
            channels: ["alipay", "unionpay", "bank"],
            cities: [],
            sourceName: "精选常驻",
            linkURL: nil,
            publishedAt: nil,
            scheduleType: "weekly",
            weekday: 6,
            dayOfMonth: 1,
            hour: 9,
            minute: 58
        )
    ]

    private let cacheURL: URL
    private let defaults: UserDefaults

    init(cacheDirectory: URL? = nil, defaults: UserDefaults = .standard) {
        let dir = cacheDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = dir.appendingPathComponent("perks_feed_cache.json")
        self.defaults = defaults
    }

    func loadSources() -> [PerkFeedSource] {
        guard let raw = defaults.string(forKey: Self.defaultSourcesKey),
              let data = raw.data(using: .utf8),
              var decoded = try? JSONDecoder().decode([PerkFeedSource].self, from: data),
              !decoded.isEmpty else {
            return Self.defaultSources
        }
        // Migrate old raw.githubusercontent.com default URL to China-accessible jsDelivr CDN
        var migrated = false
        for idx in decoded.indices {
            if decoded[idx].id == "cardvault_github_feed" && decoded[idx].urlString.contains("raw.githubusercontent.com") {
                decoded[idx].urlString = "https://cdn.jsdelivr.net/gh/joral1993/CardVault@main/feeds/perks-feed.json"
                decoded[idx].name = "CardVault 每日羊毛源 (国内高速 CDN)"
                migrated = true
            }
        }
        // Remove deprecated 403 default SMZDM direct RSS if unchanged
        let beforeCount = decoded.count
        decoded.removeAll { $0.id == "smzdm_youhui_rss" }
        if decoded.count != beforeCount { migrated = true }
        // Auto-add Flyert / SMZDM / XHS default sources for existing installs upgrading to this version
        for preset in Self.defaultSources where !decoded.contains(where: { $0.id == preset.id }) {
            decoded.append(preset)
            migrated = true
        }
        if decoded.isEmpty {
            decoded = Self.defaultSources
            migrated = true
        }
        if migrated {
            saveSources(decoded)
        }
        return decoded
    }

    func saveSources(_ sources: [PerkFeedSource]) {
        if let data = try? JSONEncoder().encode(sources),
           let str = String(data: data, encoding: .utf8) {
            defaults.set(str, forKey: Self.defaultSourcesKey)
        }
    }

    func loadPreferredCities() -> [String] {
        let raw = defaults.string(forKey: Self.preferredCitiesKey) ?? ""
        return Self.parseCitiesList(raw)
    }

    static func parseCitiesList(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，、;； /\n")
        return raw
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    func loadCachedItems() -> [RemotePerkItem] {
        if let data = try? Data(contentsOf: cacheURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode([RemotePerkItem].self, from: data), !decoded.isEmpty {
                return decoded
            }
        }
        return Self.builtInFallbackItems
    }

    func saveCachedItems(_ items: [RemotePerkItem]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    var lastSyncDate: Date? {
        let ts = defaults.double(forKey: Self.lastSyncKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    /// Read-only GET sync: never uploads any local card, account, city, or spending data.
    func syncAllEnabledSources(
        cards: [BankCard],
        notifyNewMatches: Bool = true
    ) async -> PerkFeedSyncResult {
        let sources = loadSources().filter(\.isEnabled)
        var aggregated: [RemotePerkItem] = []
        var seenInBatch = Set<String>()
        var succeeded = 0
        var failed = 0

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)

        for source in sources {
            let candidateURLs: [String]
            let trimmedURL = source.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            if source.id == "cardvault_github_feed" {
                var urls = [trimmedURL]
                for fallback in Self.defaultFeedFallbackURLs where !urls.contains(fallback) {
                    urls.append(fallback)
                }
                candidateURLs = urls
            } else if trimmedURL.hasPrefix("https://rsshub.app/") {
                let path = String(trimmedURL.dropFirst("https://rsshub.app".count))
                candidateURLs = Self.rssHubFallbackHosts.map { $0 + path }
            } else {
                candidateURLs = [trimmedURL]
            }

            var sourceSucceeded = false
            for candidate in candidateURLs {
                guard let url = URL(string: candidate) else { continue }
                do {
                    var request = URLRequest(url: url)
                    request.httpMethod = "GET"
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                    let (data, response) = try await session.data(for: request)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        continue
                    }
                    let parsed: [RemotePerkItem]
                    switch source.kind {
                    case .json:
                        parsed = try Self.parseJSONFeed(data: data, fallbackSourceName: source.name)
                    case .rss:
                        parsed = Self.parseRSSFeed(data: data, sourceName: source.name)
                    }
                    for item in parsed where !seenInBatch.contains(item.id) {
                        seenInBatch.insert(item.id)
                        aggregated.append(item)
                    }
                    sourceSucceeded = true
                    break
                } catch {
                    continue
                }
            }

            if sourceSucceeded {
                succeeded += 1
            } else {
                failed += 1
            }
        }

        // Preserve previous cache if all remote sources failed
        if aggregated.isEmpty && succeeded == 0 {
            let cached = loadCachedItems()
            return PerkFeedSyncResult(
                totalItems: cached.count,
                newItemsCount: 0,
                matchedNewItems: [],
                succeededSources: 0,
                failedSources: failed
            )
        }

        let sorted = aggregated.sorted { lhs, rhs in
            (lhs.publishedAt ?? .distantPast) > (rhs.publishedAt ?? .distantPast)
        }
        saveCachedItems(sorted)
        defaults.set(Date().timeIntervalSince1970, forKey: Self.lastSyncKey)

        let previousSeen = Set(defaults.stringArray(forKey: Self.seenIdsKey) ?? [])
        let newItems = sorted.filter { !previousSeen.contains($0.id) }
        let updatedSeen = Array(Set(previousSeen).union(sorted.map(\.id))).suffix(300)
        defaults.set(Array(updatedSeen), forKey: Self.seenIdsKey)

        let cities = loadPreferredCities()
        let matchedNew = Self.filterItems(
            newItems,
            cards: cards,
            preferredCities: cities,
            channelFilter: nil,
            onlyMyBanks: false
        ).filter { item in
            Self.isHighPriorityMatch(item: item, cards: cards, preferredCities: cities)
        }

        if notifyNewMatches && !previousSeen.isEmpty && !matchedNew.isEmpty {
            await Self.postNewPerkNotification(items: matchedNew)
        }

        return PerkFeedSyncResult(
            totalItems: sorted.count,
            newItemsCount: newItems.count,
            matchedNewItems: matchedNew,
            succeededSources: succeeded,
            failedSources: failed
        )
    }

    static func parseJSONFeed(data: Data, fallbackSourceName: String) throws -> [RemotePerkItem] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let payload = try? decoder.decode(PerkFeedPayload.self, from: data) {
            return payload.items
        }
        if let list = try? decoder.decode([RemotePerkItem].self, from: data) {
            return list
        }
        throw NSError(domain: "PerkFeedService", code: -1, userInfo: [NSLocalizedDescriptionKey: "JSON 订阅源格式无效"])
    }

    static func parseRSSFeed(data: Data, sourceName: String) -> [RemotePerkItem] {
        let parser = SimpleRSSParser()
        let rawEntries = parser.parse(data: data)
        var results: [RemotePerkItem] = []

        for entry in rawEntries.prefix(80) {
            let cleanTitle = stripHTML(entry.title)
            let cleanDesc = stripHTML(entry.summary)
            let combined = "\(cleanTitle) \(cleanDesc)"
            guard !cleanTitle.isEmpty, isFinanceOrPerkRelevant(combined) else { continue }

            let banks = extractBanks(from: combined)
            let cities = extractCities(from: combined)
            let channels = extractChannels(from: combined, banks: banks, cities: cities)
            let stableKey = entry.link ?? cleanTitle
            let id = "rss_\(stableHash(stableKey))"

            results.append(
                RemotePerkItem(
                    id: id,
                    title: cleanTitle,
                    summary: cleanDesc.isEmpty ? cleanTitle : String(cleanDesc.prefix(200)),
                    bankNames: banks,
                    channels: channels.map(\.rawValue),
                    cities: cities,
                    sourceName: sourceName,
                    linkURL: entry.link,
                    publishedAt: entry.pubDate ?? Date(),
                    scheduleType: "once",
                    weekday: 6,
                    dayOfMonth: 1,
                    hour: 9,
                    minute: 58
                )
            )
        }
        return results
    }

    static func filterItems(
        _ items: [RemotePerkItem],
        cards: [BankCard],
        preferredCities: [String],
        channelFilter: PerkChannel?,
        onlyMyBanks: Bool,
        onlyMyCities: Bool = false
    ) -> [RemotePerkItem] {
        let activeBanks = Set(cards.filter { !$0.isArchived }.map { $0.bankName.trimmingCharacters(in: .whitespacesAndNewlines) })
        let lowerCities = preferredCities.map { $0.lowercased() }

        let filtered = items.filter { item in
            if let channelFilter, !item.parsedChannels.contains(channelFilter) {
                return false
            }
            if onlyMyBanks {
                let matchesBank = !item.bankNames.isEmpty && item.bankNames.contains { b in
                    activeBanks.contains { $0.contains(b) || b.contains($0) }
                }
                if !matchesBank { return false }
            }
            if onlyMyCities && !lowerCities.isEmpty {
                let text = "\(item.title) \(item.summary) \(item.cities.joined(separator: " "))".lowercased()
                let matchesCity = lowerCities.contains { text.contains($0) }
                let isGeneralCityZone = item.cities.isEmpty && item.parsedChannels.contains(.city)
                if !matchesCity && !isGeneralCityZone { return false }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let lScore = relevanceScore(item: lhs, activeBanks: activeBanks, preferredCities: lowerCities)
            let rScore = relevanceScore(item: rhs, activeBanks: activeBanks, preferredCities: lowerCities)
            if lScore != rScore { return lScore > rScore }
            return (lhs.publishedAt ?? .distantPast) > (rhs.publishedAt ?? .distantPast)
        }
    }

    private static func isHighPriorityMatch(item: RemotePerkItem, cards: [BankCard], preferredCities: [String]) -> Bool {
        let activeBanks = Set(cards.filter { !$0.isArchived }.map(\.bankName))
        let matchesBank = item.bankNames.contains { b in activeBanks.contains { $0.contains(b) || b.contains($0) } }
        let text = "\(item.title) \(item.summary) \(item.cities.joined(separator: " "))"
        let matchesCity = preferredCities.contains { text.contains($0) }
        let matchesCoreChannel = item.parsedChannels.contains(.alipay) || item.parsedChannels.contains(.unionpay)
        return matchesBank || matchesCity || matchesCoreChannel
    }

    private static func relevanceScore(item: RemotePerkItem, activeBanks: Set<String>, preferredCities: [String]) -> Int {
        var score = 0
        if item.bankNames.contains(where: { b in activeBanks.contains { $0.contains(b) || b.contains($0) } }) {
            score += 40
        }
        let text = "\(item.title) \(item.summary) \(item.cities.joined(separator: " "))".lowercased()
        if !preferredCities.isEmpty && preferredCities.contains(where: { text.contains($0) }) {
            score += 35
        }
        if item.parsedChannels.contains(.alipay) || item.parsedChannels.contains(.unionpay) {
            score += 15
        }
        if item.parsedChannels.contains(.city) {
            score += 10
        }
        if !item.id.hasPrefix("curated_") {
            score += 5
        }
        return score
    }

    private static func postNewPerkNotification(items: [RemotePerkItem]) async {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        if items.count == 1, let first = items.first {
            content.title = "发现新羊毛 · \(first.sourceName)"
            content.body = first.title
        } else {
            content.title = "发现 \(items.count) 条新羊毛线报"
            content.body = items.prefix(2).map(\.title).joined(separator: "；")
        }
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let req = UNNotificationRequest(identifier: "cardvault.feed.\(UUID().uuidString)", content: content, trigger: trigger)
        try? await center.add(req)
    }

    // MARK: - Keyword Extraction Helpers

    private static let bankMap: [(String, [String])] = [
        ("农业银行", ["农业银行", "农行", "掌银", "精粹白", "浓情相伴"]),
        ("工商银行", ["工商银行", "工行", "爱购", "工银e生活", "刷卡金"]),
        ("建设银行", ["建设银行", "建行", "龙支付", "建行生活", "大山白"]),
        ("招商银行", ["招商银行", "招行", "掌上生活", "经典白"]),
        ("中国银行", ["中国银行", "中行", "缤纷生活"]),
        ("交通银行", ["交通银行", "交行", "买单吧", "最红星期五"]),
        ("邮储银行", ["邮储银行", "邮储", "邮政储蓄"]),
        ("中信银行", ["中信银行", "中信", "动卡空间", "9分享兑"]),
        ("光大银行", ["光大银行", "光大", "阳光惠生活"]),
        ("浦发银行", ["浦发银行", "浦发", "浦大喜奔"]),
        ("民生银行", ["民生银行", "民生", "全民生活"]),
        ("兴业银行", ["兴业银行", "兴业", "兴业生活"]),
        ("平安银行", ["平安银行", "平安口袋", "口袋银行"]),
        ("广发银行", ["广发银行", "广发", "发现精彩"]),
        ("华夏银行", ["华夏银行", "华夏", "华彩生活"]),
        ("汇丰银行", ["汇丰银行", "汇丰"])
    ]

    private static let knownCities: [String] = [
        "北京", "上海", "广州", "深圳", "苏州", "杭州", "南京", "长沙", "湖南",
        "昆明", "云南", "成都", "四川", "重庆", "武汉", "湖北", "西安", "陕西",
        "厦门", "福建", "青岛", "山东", "济南", "宁波", "浙江", "温州", "无锡",
        "常州", "南通", "徐州", "江苏", "合肥", "安徽", "福州", "泉州", "郑州",
        "河南", "天津", "大连", "沈阳", "哈尔滨", "长春", "太原", "石家庄",
        "南宁", "海口", "贵阳", "兰州", "银川", "西宁", "呼和浩特", "乌鲁木齐",
        "佛山", "东莞", "珠海", "广东", "南昌", "江西"
    ]

    private static let relevantTerms: [String] = [
        "支付宝", "云闪付", "银联", "立减", "还款", "刷卡金", "返现", "信用卡",
        "储蓄卡", "银行卡", "农行", "农业银行", "工行", "工商银行", "建行", "建设银行",
        "招行", "招商银行", "中行", "中国银行", "交行", "交通银行", "邮储", "中信",
        "光大", "浦发", "民生", "兴业", "平安", "广发", "华夏", "数币", "数字人民币",
        "微信立减金", "消费券"
    ]

    static func isFinanceOrPerkRelevant(_ text: String) -> Bool {
        relevantTerms.contains { text.contains($0) }
    }

    static func extractBanks(from text: String) -> [String] {
        bankMap.compactMap { bank, keywords in
            keywords.contains { text.contains($0) } ? bank : nil
        }
    }

    static func extractCities(from text: String) -> [String] {
        knownCities.filter { text.contains($0) }
    }

    static func extractChannels(from text: String, banks: [String], cities: [String]) -> [PerkChannel] {
        var result: [PerkChannel] = []
        if ["支付宝", "花呗", "还款立减", "收款立减", "碰一下"].contains(where: { text.contains($0) }) {
            result.append(.alipay)
        }
        if ["云闪付", "银联", "62VIP", "62vip", "无界卡", "闪付"].contains(where: { text.contains($0) }) {
            result.append(.unionpay)
        }
        if !cities.isEmpty || ["城市专区", "本地专区", "地区专属", "区域", "地方", "消费券", "限地区"].contains(where: { text.contains($0) }) {
            result.append(.city)
        }
        if !banks.isEmpty || ["立减", "刷卡金", "返现", "满减", "信用卡", "储蓄卡", "银行卡"].contains(where: { text.contains($0) }) {
            result.append(.bank)
        }
        if result.isEmpty {
            result.append(.other)
        }
        return result
    }

    static func stripHTML(_ raw: String) -> String {
        let withoutTags = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let unescaped = withoutTags
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        return unescaped
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stableHash(_ input: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}

private struct RawRSSEntry {
    var title: String = ""
    var summary: String = ""
    var link: String?
    var pubDate: Date?
}

private final class SimpleRSSParser: NSObject, XMLParserDelegate {
    private var entries: [RawRSSEntry] = []
    private var currentEntry: RawRSSEntry?
    private var currentElement: String = ""
    private var currentText: String = ""

    private static let rfc822Formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()

    private static let isoFormatter = ISO8601DateFormatter()

    func parse(data: Data) -> [RawRSSEntry] {
        entries = []
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return entries
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let lower = elementName.lowercased()
        currentElement = lower
        currentText = ""
        if lower == "item" || lower == "entry" {
            currentEntry = RawRSSEntry()
        } else if lower == "link", let href = attributeDict["href"], currentEntry != nil {
            currentEntry?.link = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let lower = elementName.lowercased()
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if currentEntry != nil {
            switch lower {
            case "title":
                if !trimmed.isEmpty { currentEntry?.title = trimmed }
            case "description", "summary", "content":
                if currentEntry?.summary.isEmpty == true && !trimmed.isEmpty {
                    currentEntry?.summary = trimmed
                }
            case "link":
                if currentEntry?.link == nil && !trimmed.isEmpty {
                    currentEntry?.link = trimmed
                }
            case "pubdate", "updated", "published":
                if currentEntry?.pubDate == nil {
                    currentEntry?.pubDate = Self.rfc822Formatter.date(from: trimmed)
                        ?? Self.isoFormatter.date(from: trimmed)
                }
            case "item", "entry":
                if let finished = currentEntry {
                    entries.append(finished)
                }
                currentEntry = nil
            default:
                break
            }
        }
        currentText = ""
    }
}
