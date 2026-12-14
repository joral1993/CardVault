import SwiftUI

struct BankPreset: Identifiable, Hashable {
    let id: String
    let bankName: String
    let shortName: String
    let startHex: String
    let endHex: String

    var gradient: LinearGradient {
        LinearGradient(
            colors: [Color(hex: startHex), Color(hex: endHex)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

enum BankPresets {
    static let cardAspectRatio: CGFloat = 1.586

    static let all: [BankPreset] = [
        BankPreset(id: "cmb", bankName: "招商银行", shortName: "招行", startHex: "B91C1C", endHex: "581C1C"),
        BankPreset(id: "icbc", bankName: "工商银行", shortName: "工行", startHex: "991B1B", endHex: "3F0D12"),
        BankPreset(id: "ccb", bankName: "建设银行", shortName: "建行", startHex: "1D4ED8", endHex: "1E293B"),
        BankPreset(id: "boc", bankName: "中国银行", shortName: "中行", startHex: "881337", endHex: "2E1025"),
        BankPreset(id: "abc", bankName: "农业银行", shortName: "农行", startHex: "047857", endHex: "064E3B"),
        BankPreset(id: "bocom", bankName: "交通银行", shortName: "交行", startHex: "1E3A8A", endHex: "0F172A"),
        BankPreset(id: "psbc", bankName: "邮储银行", shortName: "邮储", startHex: "15803D", endHex: "14532D"),
        BankPreset(id: "citic", bankName: "中信银行", shortName: "中信", startHex: "DC2626", endHex: "450A0A"),
        BankPreset(id: "ceb", bankName: "光大银行", shortName: "光大", startHex: "6D28D9", endHex: "312E81"),
        BankPreset(id: "spdb", bankName: "浦发银行", shortName: "浦发", startHex: "0369A1", endHex: "0C4A6E"),
        BankPreset(id: "cmbc", bankName: "民生银行", shortName: "民生", startHex: "0F766E", endHex: "134E4A"),
        BankPreset(id: "cib", bankName: "兴业银行", shortName: "兴业", startHex: "2563EB", endHex: "1E3A8A"),
        BankPreset(id: "pab", bankName: "平安银行", shortName: "平安", startHex: "EA580C", endHex: "7C2D12"),
        BankPreset(id: "cgb", bankName: "广发银行", shortName: "广发", startHex: "BE123C", endHex: "4C0519"),
        BankPreset(id: "hxb", bankName: "华夏银行", shortName: "华夏", startHex: "B45309", endHex: "451A03"),
        BankPreset(id: "hsbc", bankName: "汇丰银行", shortName: "汇丰", startHex: "27272A", endHex: "09090B"),
        BankPreset(id: "citi", bankName: "花旗银行", shortName: "花旗", startHex: "0284C7", endHex: "172554"),
        BankPreset(id: "scb", bankName: "渣打银行", shortName: "渣打", startHex: "0D9488", endHex: "1E3A8A"),
        BankPreset(id: "obsidian", bankName: "黑金卡面", shortName: "黑金", startHex: "334155", endHex: "0F172A"),
        BankPreset(id: "champagne", bankName: "香槟金", shortName: "香槟", startHex: "A16207", endHex: "422006"),
        BankPreset(id: "midnight", bankName: "极夜蓝", shortName: "极夜", startHex: "312E81", endHex: "020617")
    ]

    static func preset(for id: String) -> BankPreset {
        all.first(where: { $0.id == id }) ?? all[0]
    }

    static func suggestPresetId(for bankName: String) -> String {
        let lower = bankName.lowercased()
        if let match = all.first(where: { lower.contains($0.bankName.lowercased()) || lower.contains($0.shortName.lowercased()) }) {
            return match.id
        }
        return "obsidian"
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        } else {
            r = 0.15; g = 0.2; b = 0.35
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

enum CurrencyFormatter {
    static func rmb(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let number = NSDecimalNumber(decimal: amount)
        let formatted = formatter.string(from: number) ?? "\(number)"
        return "¥\(formatted)"
    }
}
