import Foundation

struct ParsedCardInfoDraft: Equatable {
    var bankName: String?
    var themePresetId: String?
    var cardType: CardType?
    var network: CardNetwork?
    var fullCardNumber: String?
    var lastFourDigits: String?
    var expiryDisplay: String?
    var creditLimit: Decimal?
    var billingDay: Int?
    var dueDay: Int?

    var recognizedFieldSummary: String {
        var parts: [String] = []
        if let bankName { parts.append(bankName) }
        if let cardType { parts.append(cardType.displayName) }
        if let network { parts.append(network.displayName) }
        if let lastFourDigits { parts.append("尾号 \(lastFourDigits)") }
        if let expiryDisplay { parts.append("有效期 \(expiryDisplay)") }
        if let creditLimit { parts.append("额度 \(CurrencyFormatter.rmb(creditLimit))") }
        if let billingDay { parts.append("账单日 \(billingDay)日") }
        if let dueDay { parts.append("还款日 \(dueDay)日") }
        return parts.isEmpty ? "未识别到明确的卡片字段，请手动填写" : "已自动识别：" + parts.joined(separator: " · ")
    }
}

struct CardInfoOCRParser {
    private static let englishBankAliases: [(alias: String, bankName: String, presetId: String)] = [
        ("CHINA MERCHANTS BANK", "招商银行", "cmb"),
        ("ICBC", "工商银行", "icbc"),
        ("INDUSTRIAL AND COMMERCIAL BANK", "工商银行", "icbc"),
        ("CHINA CONSTRUCTION BANK", "建设银行", "ccb"),
        ("BANK OF CHINA", "中国银行", "boc"),
        ("AGRICULTURAL BANK OF CHINA", "农业银行", "abc"),
        ("BANK OF COMMUNICATIONS", "交通银行", "bocom"),
        ("BOCOM", "交通银行", "bocom"),
        ("POSTAL SAVINGS BANK", "邮储银行", "psbc"),
        ("PSBC", "邮储银行", "psbc"),
        ("CHINA CITIC BANK", "中信银行", "citic"),
        ("CITIC", "中信银行", "citic"),
        ("EVERBRIGHT", "光大银行", "ceb"),
        ("SPDB", "浦发银行", "spdb"),
        ("MINSHENG", "民生银行", "cmbc"),
        ("INDUSTRIAL BANK", "兴业银行", "cib"),
        ("PING AN", "平安银行", "pab"),
        ("GUANGFA", "广发银行", "cgb"),
        ("CGB", "广发银行", "cgb"),
        ("HUA XIA", "华夏银行", "hxb"),
        ("HSBC", "汇丰银行", "hsbc"),
        ("CITIBANK", "花旗银行", "citi"),
        ("STANDARD CHARTERED", "渣打银行", "scb")
    ]

    static func parse(blocks: [OCRTextBlock]) -> ParsedCardInfoDraft {
        var draft = ParsedCardInfoDraft()
        guard !blocks.isEmpty else { return draft }

        let allText = blocks.map(\.text).joined(separator: "\n")
        let upperAll = allText.uppercased()

        // 1. Bank name & preset
        if let bank = detectBank(in: allText, upperAll: upperAll) {
            draft.bankName = bank.bankName
            draft.themePresetId = bank.presetId
        }

        // 2. Full card number (15-19 digits, allowing spaces or hyphens) or masked tail
        if let fullNumber = extractFullCardNumber(from: blocks) {
            draft.fullCardNumber = fullNumber
            draft.lastFourDigits = String(fullNumber.suffix(4))
        } else if let tail = extractMaskedTail(from: allText) {
            draft.lastFourDigits = tail
        }

        // 3. Card network (text first, then BIN prefix fallback)
        draft.network = detectNetwork(in: upperAll, fullCardNumber: draft.fullCardNumber)

        // 4. Card type (credit vs debit)
        if upperAll.contains("借记卡") || upperAll.contains("储蓄卡") || upperAll.contains("DEBIT") {
            draft.cardType = .debit
        } else if upperAll.contains("信用卡") || upperAll.contains("贷记卡") || upperAll.contains("CREDIT") || upperAll.contains("PLATINUM") || upperAll.contains("白金") {
            draft.cardType = .credit
        }

        // 5. Expiry date (MM/YY or MM/YYYY)
        draft.expiryDisplay = extractExpiry(from: allText)

        // 6. Credit limit, billing day, due day (from UnionPay / Bank App screenshots)
        draft.creditLimit = extractCreditLimit(from: allText)
        draft.billingDay = extractDay(afterKeywords: ["账单日", "出账日"], in: allText)
        draft.dueDay = extractDay(afterKeywords: ["还款日", "到期还款日"], in: allText)

        return draft
    }

    private static func detectBank(in text: String, upperAll: String) -> (bankName: String, presetId: String)? {
        let genericIds: Set<String> = ["obsidian", "champagne", "midnight"]
        for preset in BankPresets.all where !genericIds.contains(preset.id) {
            if text.contains(preset.bankName) {
                return (preset.bankName, preset.id)
            }
        }
        for preset in BankPresets.all where !genericIds.contains(preset.id) {
            if !preset.shortName.isEmpty && text.contains(preset.shortName) {
                return (preset.bankName, preset.id)
            }
        }
        for item in englishBankAliases {
            if upperAll.contains(item.alias) {
                return (item.bankName, item.presetId)
            }
        }
        return nil
    }

    private static func extractFullCardNumber(from blocks: [OCRTextBlock]) -> String? {
        // Check individual blocks first, then adjacent same-row blocks (physical cards often split 4x4 groups)
        let sorted = blocks.sorted { $0.midY > $1.midY }
        var candidateLines: [String] = sorted.map(\.text)

        // Merge same-row blocks
        var rows: [[OCRTextBlock]] = []
        for blk in sorted {
            if let last = rows.indices.last, abs((rows[last].first?.midY ?? 0) - blk.midY) <= 0.025 {
                rows[last].append(blk)
            } else {
                rows.append([blk])
            }
        }
        for row in rows {
            let joined = row.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ")
            candidateLines.append(joined)
        }

        let pattern = #"(?<!\d)(?:\d[\s-]?){15,19}(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        for line in candidateLines {
            let matches = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
            for m in matches {
                guard let r = Range(m.range, in: line) else { continue }
                let digits = line[r].filter(\.isNumber)
                if (15...19).contains(digits.count) {
                    return String(digits)
                }
            }
        }
        return nil
    }

    private static func extractMaskedTail(from text: String) -> String? {
        let patterns = [
            #"(?:\*{2,}|•{2,})[ \t]*(\d{4})(?!\d)"#,
            #"(?:尾号|信用卡|储蓄卡|借记卡)[ \t]*[\(（]?[ \t]*(\d{4})[ \t]*[\)）]?(?!\d)"#
        ]
        for p in patterns {
            if let regex = try? NSRegularExpression(pattern: p),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    private static func detectNetwork(in upperAll: String, fullCardNumber: String?) -> CardNetwork? {
        if upperAll.contains("UNIONPAY") || upperAll.contains("银联") { return .unionPay }
        if upperAll.contains("MASTERCARD") || upperAll.contains("万事达") { return .mastercard }
        if upperAll.contains("VISA") { return .visa }
        if upperAll.contains("AMEX") || upperAll.contains("AMERICAN EXPRESS") || upperAll.contains("运通") { return .amex }
        if upperAll.contains("JCB") { return .jcb }

        if let num = fullCardNumber {
            if num.hasPrefix("62") || num.hasPrefix("81") { return .unionPay }
            if num.hasPrefix("4") { return .visa }
            if num.hasPrefix("34") || num.hasPrefix("37") { return .amex }
            if num.hasPrefix("35") { return .jcb }
            if let prefix2 = Int(num.prefix(2)), (51...55).contains(prefix2) { return .mastercard }
            if let prefix4 = Int(num.prefix(4)), (2221...2720).contains(prefix4) { return .mastercard }
        }
        return nil
    }

    private static func extractExpiry(from text: String) -> String? {
        let pattern = #"(?<!\d)(0[1-9]|1[0-2])\s*/\s*(?:20)?(\d{2})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let mr = Range(m.range(at: 1), in: text),
              let yr = Range(m.range(at: 2), in: text) else {
            return nil
        }
        return "\(text[mr])/\(text[yr])"
    }

    private static func extractCreditLimit(from text: String) -> Decimal? {
        let pattern = #"(?:固定额度|信用额度|总额度|授信额度)\s*[:：]?\s*[¥￥]?\s*(\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else {
            return nil
        }
        let cleaned = String(text[r]).replacingOccurrences(of: ",", with: "")
        return Decimal(string: cleaned)
    }

    private static func extractDay(afterKeywords keywords: [String], in text: String) -> Int? {
        for kw in keywords {
            let pattern = "\(kw)\\s*[:：]?\\s*(?:每月)?\\s*(\\d{1,2})\\s*[日号]?"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text),
               let day = Int(text[r]),
               (1...28).contains(day) {
                return day
            }
        }
        return nil
    }
}
