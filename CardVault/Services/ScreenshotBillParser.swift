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
    var transactionType: TransactionType
    var suggestedCardId: UUID?
    var isPossibleDuplicate: Bool
    var isSelected: Bool

    var isRefund: Bool {
        get { transactionType == .refund }
        set { transactionType = newValue ? .refund : .expense }
    }

    init(
        id: UUID = UUID(),
        amount: Decimal,
        date: Date,
        merchant: String,
        category: SpendingCategory = .other,
        transactionType: TransactionType = .expense,
        suggestedCardId: UUID? = nil,
        isPossibleDuplicate: Bool = false,
        isSelected: Bool = true
    ) {
        self.id = id
        self.amount = amount
        self.date = date
        self.merchant = merchant
        self.category = category
        self.transactionType = transactionType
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
        "不计入", "净收支", "结余", "收支明细",
        "应还金额", "最低还款", "剩余应还", "本期应还", "已出账单", "未出账单", "合计", "共支出"
    ]

    private static let repaymentKeywords: [String] = [
        "自动还款", "还信用卡", "还款入账", "约定还款", "跨行还款", "他行还款", "购汇还款", "还款"
    ]

    private static let refundKeywords: [String] = [
        "退款", "退货", "返现", "冲正", "撤销", "退回", "退税"
    ]

    private static let incomeKeywords: [String] = [
        "工资", "代发", "转入", "收款", "利息", "分红", "红包", "报销", "收益", "奖金", "入账"
    ]

    private static let uiFillerTokens: [String] = [
        "交易成功", "支付成功", "已入账", "已记账", "消费入账", "银联消费", "网上支付", "账单查询", "收支明细"
    ]

    private static let standaloneFillerTokens: Set<String> = [
        "人民币", "CNY", "RMB", "跨行消费", "刷卡金", "消费", "转账", "账单查询", "收支", "收支明细"
    ]

    private static let pageHeaderNoise: Set<String> = [
        "账单查询", "收支", "收支明细", "账单明细", "交易明细", "分期还款", "立即还款", "筛选"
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
        forcedCardId: UUID? = nil,
        fallbackCardId: UUID? = nil,
        existingDrafts: [ParsedTransactionDraft] = [],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ParsedTransactionDraft] {
        guard !blocks.isEmpty else { return [] }

        let activeCards = cards.filter { !$0.isArchived }
        let validForcedCardId = activeCards.contains(where: { $0.id == forcedCardId }) ? forcedCardId : nil
        let validFallbackCardId = activeCards.contains(where: { $0.id == fallbackCardId }) ? fallbackCardId : nil
        let fullText = blocks.map(\.text).joined(separator: "\n")
        let defaultCardId = validForcedCardId ?? matchCard(in: fullText, cards: activeCards)?.id ?? validFallbackCardId

        // Reject rows that are clearly summary bars (e.g., two unrelated numbers on a header line like "3,830.00 -118.00")
        let rows = groupIntoVisualRows(blocks.filter { $0.midY <= 0.94 && $0.midY >= 0.05 })
        var drafts: [ParsedTransactionDraft] = []
        let refComps = calendar.dateComponents([.year, .month], from: referenceDate)
        var currentYearMonth: (year: Int, month: Int) = (refComps.year ?? 2026, refComps.month ?? 1)
        var currentSectionDate: Date? = nil

        for index in rows.indices {
            let rowText = rows[index].combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if rowText.isEmpty { continue }

            // Track page-level YYYY-MM / YYYY年MM月 headers (e.g. "2026-12 信用卡(9578)")
            if let ym = extractYearMonth(from: rowText) {
                currentYearMonth = ym
            }

            // Check if any left-side block in this row is a standalone day pill ("08日", "04日", "01日")
            for blk in rows[index].blocks where blk.minX < 0.45 {
                if let pillDate = extractDayOnlyDate(from: blk.text, yearMonthHint: currentYearMonth, calendar: calendar) {
                    currentSectionDate = pillDate
                }
            }

            let rowDate = extractDate(
                from: rowText,
                yearMonthHint: currentYearMonth,
                referenceDate: referenceDate,
                calendar: calendar
            )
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

            // If previous row is a summary header like "本月支出" / "不计入" right above a bare number row, skip
            if index > 0 && abs(rows[index - 1].midY - rows[index].midY) <= 0.045 && isNoiseRow(rows[index - 1].combinedText) {
                let leftClean = cleanMerchantText(from: rowText, amountToken: amountMatch?.rawToken ?? "")
                if leftClean.isEmpty || isPureNumberToken(leftClean) {
                    continue
                }
            }

            guard let matched = amountMatch, matched.amount > 0 else { continue }

            // Check next row for a date/time/card-tail if this row doesn't have one (common in WeChat/bank bills)
            var txDate = rowDate
            var txTime = extractTime(from: rowText)
            var nextRowTextForCard = ""
            if index + 1 < rows.count {
                let nextText = rows[index + 1].combinedText
                if extractAmount(from: nextText) == nil {
                    nextRowTextForCard = nextText
                    if txDate == nil {
                        txDate = extractDate(
                            from: nextText,
                            yearMonthHint: currentYearMonth,
                            referenceDate: referenceDate,
                            calendar: calendar
                        )
                    }
                    if txTime == nil {
                        txTime = extractTime(from: nextText)
                    }
                }
            }
            let baseDate = txDate ?? currentSectionDate ?? referenceDate
            let finalDate = applyTime(txTime, to: baseDate, calendar: calendar)

            var merchant = cleanMerchantText(from: rowText, amountToken: matched.rawToken)
            if isPureNumberToken(merchant) {
                // Likely a two-column summary header row (e.g. "3,830.00   118.00"), not a transaction
                continue
            }

            // Format A (ICBC / 3-line bill): date + amount share Row 1, card tail on Row 2, merchant on Row 3 BELOW.
            // Format B (ABC / 2-line bill): merchant is on/ABOVE amount row, card tail + time BELOW.
            var extraContextForType = nextRowTextForCard
            if merchant.isEmpty {
                if rowDate != nil {
                    // Search DOWNWARD first (up to 2 rows below, stopping at next amount or date row)
                    for forward in 1...2 {
                        let nextIdx = index + forward
                        guard nextIdx < rows.count else { break }
                        let nextRow = rows[nextIdx]
                        if abs(rows[index].midY - nextRow.midY) > 0.11 { break }
                        let rawNext = nextRow.combinedText
                        if extractAmount(from: rawNext) != nil { break }
                        if extractDate(from: rawNext, yearMonthHint: currentYearMonth, referenceDate: referenceDate, calendar: calendar) != nil {
                            break
                        }
                        if isNoiseRow(rawNext) { continue }
                        extraContextForType += " " + rawNext
                        let cleanedNext = cleanMerchantText(from: rawNext, amountToken: "")
                        if !cleanedNext.isEmpty && !isPureNumberToken(cleanedNext) && !pageHeaderNoise.contains(cleanedNext) {
                            merchant = cleanedNext
                            break
                        }
                    }
                }

                // Fallback / Format B: search UPWARD (up to 2 rows above)
                if merchant.isEmpty {
                    let currentY = rows[index].midY
                    for back in 1...2 {
                        let prevIdx = index - back
                        guard prevIdx >= 0 else { break }
                        let prevRow = rows[prevIdx]
                        if abs(prevRow.midY - currentY) > 0.08 { break }
                        let rawPrev = prevRow.combinedText
                        if extractAmount(from: rawPrev) != nil { break }
                        if isNoiseRow(rawPrev) { continue }
                        if extractDate(from: rawPrev, yearMonthHint: currentYearMonth, referenceDate: referenceDate, calendar: calendar) != nil {
                            continue
                        }
                        let cleanedPrev = cleanMerchantText(from: rawPrev, amountToken: "")
                        if !cleanedPrev.isEmpty && !isPureNumberToken(cleanedPrev) && !pageHeaderNoise.contains(cleanedPrev) {
                            merchant = cleanedPrev
                            break
                        }
                    }
                }
            }

            let rowCardId = validForcedCardId ?? matchCard(in: "\(rowText) \(extraContextForType)", cards: activeCards)?.id ?? defaultCardId
            let combinedForType = "\(rowText) \(merchant)"
            let txType: TransactionType
            if matched.isNegativeSign {
                // Explicit minus sign is always an expense
                txType = .expense
            } else if repaymentKeywords.contains(where: { combinedForType.contains($0) }) {
                txType = .repayment
            } else if refundKeywords.contains(where: { combinedForType.contains($0) }) {
                txType = .refund
            } else if incomeKeywords.contains(where: { combinedForType.contains($0) }) || matched.isPositiveSign {
                txType = .income
            } else {
                txType = .expense
            }

            if merchant.isEmpty {
                switch txType {
                case .repayment: merchant = "信用卡还款"
                case .refund: merchant = "退款记录"
                case .income: merchant = "收入记录"
                case .expense: merchant = "消费记录"
                }
            }

            let category = txType == .repayment ? .billSummary : guessCategory(for: merchant)
            let isDuplicate = checkDuplicate(
                cardId: rowCardId,
                date: finalDate,
                amount: matched.amount,
                merchant: merchant,
                transactionType: txType,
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
                    transactionType: txType,
                    suggestedCardId: rowCardId,
                    isPossibleDuplicate: isDuplicate,
                    isSelected: true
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
        let isPositiveSign: Bool
        let isNegativeSign: Bool
        let rawToken: String
    }

    private static func extractAmount(from text: String) -> AmountMatch? {
        // Matches either:
        // 1) Two-decimal amounts: -38.50, – ¥ 666.00, ¥1,234.56, ¥ +129.00, 50.00元
        // 2) Integer amounts with explicit currency symbol/unit: ¥100, -¥88, 50元
        let pattern = #"([+\-−–—－＋])?\s*([¥￥])?\s*([+\-−–—－＋])?\s*(\d{1,3}(?:,\d{3})*(?:\.\d{2})|\d+\.\d{2}|\d+(?:,\d{3})*)\s*(元)?"#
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
            let isPositiveSign = (sign == "+" || sign == "＋")
            let isNegativeSign = (!sign.isEmpty && !isPositiveSign)
            return AmountMatch(amount: decimal, isPositiveSign: isPositiveSign, isNegativeSign: isNegativeSign, rawToken: rawToken)
        }
        return nil
    }

    private static func extractYearMonth(from text: String) -> (year: Int, month: Int)? {
        // Match YYYY-MM, YYYY/MM, YYYY年MM月 (not followed by a day)
        let pattern = #"(20\d{2})\s*[-/年]\s*(\d{1,2})\s*月?(?![-/]\d|\d|日)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let yr = Range(match.range(at: 1), in: text),
              let mr = Range(match.range(at: 2), in: text),
              let y = Int(text[yr]),
              let m = Int(text[mr]),
              (1...12).contains(m) else {
            return nil
        }
        return (y, m)
    }

    private static func extractDate(
        from text: String,
        yearMonthHint: (year: Int, month: Int),
        referenceDate: Date,
        calendar: Calendar
    ) -> Date? {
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

        // Pattern 3: Day-only section header like "08日" or "8日" (uses page-level YYYY-MM header)
        if let dayOnly = extractDayOnlyDate(from: text, yearMonthHint: yearMonthHint, calendar: calendar) {
            return dayOnly
        }

        return nil
    }

    private static func extractDayOnlyDate(
        from text: String,
        yearMonthHint: (year: Int, month: Int),
        calendar: Calendar
    ) -> Date? {
        let dayOnlyPattern = #"^\s*(\d{1,2})\s*[日号]\s*$"#
        guard let regex = try? NSRegularExpression(pattern: dayOnlyPattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let dr = Range(match.range(at: 1), in: text),
              let d = Int(text[dr]),
              (1...31).contains(d) else {
            return nil
        }
        return CreditCardCycleEngine.clampedDate(
            year: yearMonthHint.year,
            month: yearMonthHint.month,
            day: d,
            calendar: calendar
        )
    }

    private static func isPureNumberToken(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let stripped = trimmed
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "￥", with: "")
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: "-", with: "")
        return Decimal(string: stripped) != nil
    }

    private static func extractTime(from text: String) -> (hour: Int, minute: Int, second: Int)? {
        let pattern = #"(?<!\d)([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let hr = Range(match.range(at: 1), in: text),
              let mr = Range(match.range(at: 2), in: text),
              let hour = Int(text[hr]),
              let minute = Int(text[mr]) else {
            return nil
        }
        let second: Int
        if let sr = Range(match.range(at: 3), in: text), let s = Int(text[sr]) {
            second = s
        } else {
            second = 0
        }
        return (hour, minute, second)
    }

    private static func applyTime(
        _ time: (hour: Int, minute: Int, second: Int)?,
        to date: Date,
        calendar: Calendar
    ) -> Date {
        guard let time else { return date }
        var comps = calendar.dateComponents([.year, .month, .day], from: date)
        comps.hour = time.hour
        comps.minute = time.minute
        comps.second = time.second
        return calendar.date(from: comps) ?? date
    }

    private static func cleanMerchantText(from rowText: String, amountToken: String) -> String {
        var cleaned = amountToken.isEmpty ? rowText : rowText.replacingOccurrences(of: amountToken, with: "")
        for filler in uiFillerTokens {
            cleaned = cleaned.replacingOccurrences(of: filler, with: "")
        }
        let stripPatterns = [
            #"20\d{2}\s*[-/年]\s*\d{1,2}\s*[-/月]\s*\d{1,2}日?"#,
            #"\d{1,2}\s*[-/月]\s*\d{1,2}日?"#,
            #"(?<!\d)\d{1,2}\s*[日号](?!\d)"#,
            #"\d{1,2}:\d{2}(:\d{2})?"#,
            #"(?:信用卡|储蓄卡|借记卡|银行卡|尾号)\s*[\(（]?\d{4}[\)）]?"#,
            #"[>›»|•·©®™°★☆●○■□▲△◆◇]+"#
        ]
        for p in stripPatterns {
            if let regex = try? NSRegularExpression(pattern: p) {
                cleaned = regex.stringByReplacingMatches(
                    in: cleaned,
                    range: NSRange(cleaned.startIndex..., in: cleaned),
                    withTemplate: " "
                )
            }
        }
        // Drop isolated 1-char ASCII/symbol OCR icon artifacts & single icon badges ("付", "收", "转")
        let iconBadges: Set<String> = ["付", "收", "转", "退", "还"]
        let tokens = cleaned
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .enumerated()
            .filter { idx, token in
                let trimmed = token.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
                guard !trimmed.isEmpty else { return false }
                if standaloneFillerTokens.contains(trimmed) { return false }
                if idx == 0 && iconBadges.contains(trimmed) { return false }
                let hasChinese = trimmed.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
                if hasChinese { return true }
                return trimmed.count >= 2 && trimmed.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
            }
            .map(\.element)
        return tokens
            .joined(separator: " ")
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
        merchant: String,
        transactionType: TransactionType,
        existingRecords: [SpendingRecord],
        priorDrafts: [ParsedTransactionDraft],
        calendar: Calendar
    ) -> Bool {
        let targetCents = SpendingRecord.decimalToCents(amount)
        let normalizedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func isSameTimestamp(_ a: Date, _ b: Date) -> Bool {
            guard calendar.isDate(a, inSameDayAs: b) else { return false }
            let ca = calendar.dateComponents([.hour, .minute], from: a)
            let cb = calendar.dateComponents([.hour, .minute], from: b)
            return ca.hour == cb.hour && ca.minute == cb.minute
        }

        let matchesExisting = existingRecords.contains { rec in
            let sameAmount = rec.amountCents == targetCents
            let sameType = rec.transactionType == transactionType
            let sameTime = isSameTimestamp(rec.date, date)
            let sameMerchant = rec.merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedMerchant
            let sameCard = (cardId == nil) ? (rec.card == nil) : (rec.card?.id == cardId)
            return sameAmount && sameType && sameTime && sameMerchant && sameCard
        }
        if matchesExisting { return true }

        return priorDrafts.contains { draft in
            let sameAmount = SpendingRecord.decimalToCents(draft.amount) == targetCents
            let sameType = draft.transactionType == transactionType
            let sameTime = isSameTimestamp(draft.date, date)
            let sameMerchant = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedMerchant
            let sameCard = draft.suggestedCardId == cardId
            return sameAmount && sameType && sameTime && sameMerchant && sameCard
        }
    }
}
