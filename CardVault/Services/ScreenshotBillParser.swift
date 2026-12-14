import Foundation

struct OCRTextBlock: Equatable {
    let text: String
    let minX: Double
    let midY: Double
}

struct ParsedTransactionDraft: Identifiable, Equatable {
    let id: UUID
    var amount: Decimal
    var date: Date
    var merchant: String
    var category: SpendingCategory
    var isRefund: Bool
    var suggestedCardId: UUID?
    var isPossibleDuplicate: Bool
    var isSelected: Bool

    init(
        id: UUID = UUID(),
        amount: Decimal,
        date: Date,
        merchant: String,
        category: SpendingCategory = .other,
        isRefund: Bool = false,
        suggestedCardId: UUID? = nil,
        isPossibleDuplicate: Bool = false,
        isSelected: Bool = true
    ) {
        self.id = id
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.category = category
        self.isRefund = isRefund
        self.suggestedCardId = suggestedCardId
        self.isPossibleDuplicate = isPossibleDuplicate
        self.isSelected = isSelected
    }
}

struct ScreenshotBillParser {
    private static let noiseKeywords: [String] = [
        "可用额度", "信用额度", "固定额度", "临时额度", "当前余额", "账户余额", "余额",
        "总资产", "总负债", "积分", "账单总额", "本月支出", "本月收入", "总支出", "总收入",
        "支出¥", "支出￥", "支出:", "支出：", "收入¥", "收入￥", "收入:", "收入：",
        "应还金额", "最低还款", "剩余应还", "本期应还", "已出账单", "未出账单", "合计", "共支出",
        "还款", "自动还款", "还信用卡"
    ]

    private static let refundKeywords: [String] = [
        "退款", "退货", "返现", "冲正", "撤销", "转入"
    ]

    private struct VisualRow {
        var midY: Double
        var blocks: [OCRTextBlock]

        var combinedText: String {
            blocks.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ")
        }
    }

    static func parse(
        blocks: [OCRTextBlock],
        cards: [BankCard],
        existingRecords: [SpendingRecord],
        fallbackCardId: UUID? = nil,
        existingDrafts: [ParsedTransactionDraft] = [],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ParsedTransactionDraft] {
        guard !blocks.isEmpty else { return [] }

        let activeCards = cards.filter { !$0.isArchived }
        let validFallbackCardId = activeCards.contains(where: { $0.id == fallbackCardId }) ? fallbackCardId : nil
        let fullText = blocks.map(\.text).joined(separator: "\n")
        let defaultCardId = matchCard(in: fullText, cards: activeCards)?.id ?? validFallbackCardId

        let rows = groupIntoVisualRows(blocks)
        var drafts: [ParsedTransactionDraft] = []
        var currentSectionDate: Date? = nil

        for index in rows.indices {
            let rowText = rows[index].combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if rowText.isEmpty { continue }

            let rowDate = extractDate(from: rowText, referenceDate: referenceDate, calendar: calendar)
            let amountMatch = extractAmount(from: rowText)

            if amountMatch == nil {
                if let d = rowDate {
                    currentSectionDate = d
                }
                continue
            }

            if isNoiseRow(rowText) {
                continue
            }

            guard let matched = amountMatch, matched.amount > 0 else { continue }

            // Check next row for a date if this row doesn't have one (common in WeChat/bank bills)
            var txDate = rowDate
            if txDate == nil, index + 1 < rows.count {
                let nextText = rows[index + 1].combinedText
                if extractAmount(from: nextText) == nil {
                    txDate = extractDate(from: nextText, referenceDate: referenceDate, calendar: calendar)
                }
            }
            let finalDate = txDate ?? currentSectionDate ?? referenceDate

            var merchant = cleanMerchantText(from: rowText, amountToken: matched.rawToken)
            if merchant.isEmpty, index > 0 {
                let prevText = rows[index - 1].combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
                if extractAmount(from: prevText) == nil && !isNoiseRow(prevText) && extractDate(from: prevText, referenceDate: referenceDate, calendar: calendar) == nil {
                    merchant = prevText
                }
            }
            if merchant.isEmpty {
                merchant = matched.isRefund ? "退款记录" : "消费记录"
            }

            let rowCardId = matchCard(in: rowText, cards: activeCards)?.id ?? defaultCardId
            let isRefund = matched.isRefund || refundKeywords.contains(where: { rowText.contains($0) })
            let category = guessCategory(for: merchant)
            let isDuplicate = checkDuplicate(
                cardId: rowCardId,
                date: finalDate,
                amount: matched.amount,
                isRefund: isRefund,
                existingRecords: existingRecords,
                priorDrafts: existingDrafts + drafts,
                calendar: calendar
            )

            drafts.append(
                ParsedTransactionDraft(
                    amount: matched.amount,
                    date: finalDate,
                    merchant: merchant,
                    category: category,
                    isRefund: isRefund,
                    suggestedCardId: rowCardId,
                    isPossibleDuplicate: isDuplicate,
                    isSelected: !isDuplicate
                )
            )
        }

        return drafts
    }

    private static func groupIntoVisualRows(_ blocks: [OCRTextBlock]) -> [VisualRow] {
        // Vision midY: 1.0 is top, 0.0 is bottom
        let sorted = blocks.sorted { $0.midY > $1.midY }
        var rows: [VisualRow] = []
        let tolerance = 0.018

        for block in sorted {
            if let lastIdx = rows.indices.last, abs(rows[lastIdx].midY - block.midY) <= tolerance {
                rows[lastIdx].blocks.append(block)
            } else {
                rows.append(VisualRow(midY: block.midY, blocks: [block]))
            }
        }
        return rows
    }

    private static func isNoiseRow(_ text: String) -> Bool {
        noiseKeywords.contains { text.contains($0) }
    }

    private static func matchCard(in text: String, cards: [BankCard]) -> BankCard? {
        // Priority 1: match by last 4 digits
        for card in cards {
            let tail = card.lastFourDigits.trimmingCharacters(in: .whitespacesAndNewlines)
            if tail.count == 4 && text.contains(tail) {
                return card
            }
        }
        // Priority 2: match by bank name or short name
        for card in cards {
            let preset = BankPresets.preset(for: card.themePresetId)
            if text.contains(card.bankName) || (!preset.shortName.isEmpty && text.contains(preset.shortName)) {
                return card
            }
        }
        return nil
    }

    private struct AmountMatch {
        let amount: Decimal
        let isRefund: Bool
        let rawToken: String
    }

    private static func extractAmount(from text: String) -> AmountMatch? {
        // Matches either:
        // 1) Two-decimal amounts: -38.50, ¥1,234.56, ¥ +129.00, 50.00元
        // 2) Integer amounts with explicit currency symbol/unit: ¥100, -¥88, 50元
        let pattern = #"([+-])?\s*([¥￥])?\s*([+-])?\s*(\d{1,3}(?:,\d{3})*(?:\.\d{2})|\d+\.\d{2}|\d+(?:,\d{3})*)\s*(元)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: nsRange)

        for match in matches.reversed() {
            guard let fullRange = Range(match.range, in: text),
                  let numRange = Range(match.range(at: 4), in: text) else {
                continue
            }
            let numStrRaw = String(text[numRange])
            let hasDecimal = numStrRaw.contains(".")
            let hasCurrency = (match.range(at: 2).location != NSNotFound) || (match.range(at: 5).location != NSNotFound)
            if !hasDecimal && !hasCurrency {
                continue
            }

            let rawToken = String(text[fullRange])
            let sign1 = Range(match.range(at: 1), in: text).map { String(text[$0]) } ?? ""
            let sign2 = Range(match.range(at: 3), in: text).map { String(text[$0]) } ?? ""
            let sign = !sign1.isEmpty ? sign1 : sign2

            let numStr = numStrRaw.replacingOccurrences(of: ",", with: "")
            guard let decimal = Decimal(string: numStr), decimal > 0 else { continue }
            let isRefund = (sign == "+")
            return AmountMatch(amount: decimal, isRefund: isRefund, rawToken: rawToken)
        }
        return nil
    }

    private static func extractDate(from text: String, referenceDate: Date, calendar: Calendar) -> Date? {
        let refComps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        let refYear = refComps.year ?? 2026

        if text.contains("今天") {
            return calendar.startOfDay(for: referenceDate)
        }
        if text.contains("昨天") {
            return calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: referenceDate))
        }

        // Pattern 1: YYYY-MM-DD or YYYY/MM/DD or YYYY年MM月DD日
        let fullPattern = #"(20\d{2})\s*[-/年]\s*(\d{1,2})\s*[-/月]\s*(\d{1,2})日?"#
        if let regex = try? NSRegularExpression(pattern: fullPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let yr = Range(match.range(at: 1), in: text),
           let mr = Range(match.range(at: 2), in: text),
           let dr = Range(match.range(at: 3), in: text),
           let y = Int(text[yr]), let m = Int(text[mr]), let d = Int(text[dr]),
           (1...12).contains(m), (1...31).contains(d) {
            return CreditCardCycleEngine.clampedDate(year: y, month: m, day: d, calendar: calendar)
        }

        // Pattern 2: MM-DD or MM/DD or MM月DD日
        let shortPattern = #"(?<!\d)(\d{1,2})\s*[-/月]\s*(\d{1,2})日?(?!\d)"#
        if let regex = try? NSRegularExpression(pattern: shortPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let mr = Range(match.range(at: 1), in: text),
           let dr = Range(match.range(at: 2), in: text),
           let m = Int(text[mr]), let d = Int(text[dr]),
           (1...12).contains(m), (1...31).contains(d) {
            var y = refYear
            if let refMonth = refComps.month, m > refMonth + 1 {
                y -= 1
            }
            return CreditCardCycleEngine.clampedDate(year: y, month: m, day: d, calendar: calendar)
        }

        return nil
    }

    private static func cleanMerchantText(from rowText: String, amountToken: String) -> String {
        var cleaned = rowText.replacingOccurrences(of: amountToken, with: "")
        let stripPatterns = [
            #"20\d{2}\s*[-/年]\s*\d{1,2}\s*[-/月]\s*\d{1,2}日?"#,
            #"\d{1,2}\s*[-/月]\s*\d{1,2}日?"#,
            #"\d{1,2}:\d{2}(:\d{2})?"#
        ]
        for p in stripPatterns {
            if let regex = try? NSRegularExpression(pattern: p) {
                cleaned = regex.stringByReplacingMatches(
                    in: cleaned,
                    range: NSRange(cleaned.startIndex..., in: cleaned),
                    withTemplate: ""
                )
            }
        }
        return cleaned
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private static func guessCategory(for merchant: String) -> SpendingCategory {
        let lower = merchant.lowercased()
        let rules: [(SpendingCategory, [String])] = [
            (.dining, ["星巴克", "瑞幸", "美团", "饿了么", "麦当劳", "肯德基", "餐饮", "饭店", "咖啡", "奶茶", "海底捞", "喜茶", "霸王茶姬"]),
            (.transport, ["滴滴", "高德", "地铁", "公交", "12306", "高铁", "航空", "中石油", "中石化", "加油", "停车", "高速", "打车"]),
            (.shopping, ["淘宝", "天猫", "京东", "拼多多", "抖音", "apple", "山姆", "盒马", "超市", "百货", "优衣库"]),
            (.utilities, ["电费", "水费", "燃气", "话费", "联通", "移动", "电信", "宽带", "物业"]),
            (.entertainment, ["电影", "猫眼", "steam", "会员", "视频", "音乐", "游戏", "ktv"])
        ]
        for (cat, keywords) in rules {
            if keywords.contains(where: { lower.contains($0) }) {
                return cat
            }
        }
        return .other
    }

    private static func checkDuplicate(
        cardId: UUID?,
        date: Date,
        amount: Decimal,
        isRefund: Bool,
        existingRecords: [SpendingRecord],
        priorDrafts: [ParsedTransactionDraft],
        calendar: Calendar
    ) -> Bool {
        let targetCents = SpendingRecord.decimalToCents(amount)
        let matchesExisting = existingRecords.contains { rec in
            let sameAmount = rec.amountCents == targetCents
            let sameRefund = rec.isRefund == isRefund
            let sameDay = calendar.isDate(rec.date, inSameDayAs: date)
            let sameCard = (cardId == nil) ? (rec.card == nil) : (rec.card?.id == cardId)
            return sameAmount && sameRefund && sameDay && sameCard
        }
        if matchesExisting { return true }

        return priorDrafts.contains { draft in
            let sameAmount = SpendingRecord.decimalToCents(draft.amount) == targetCents
            let sameRefund = draft.isRefund == isRefund
            let sameDay = calendar.isDate(draft.date, inSameDayAs: date)
            let sameCard = draft.suggestedCardId == cardId
            return sameAmount && sameRefund && sameDay && sameCard
        }
    }
}
