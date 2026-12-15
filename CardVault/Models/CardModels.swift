import Foundation

enum CardType: String, Codable, CaseIterable, Identifiable {
    case credit
    case debit

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .credit: return "信用卡"
        case .debit: return "储蓄卡"
        }
    }
}

enum CardNetwork: String, Codable, CaseIterable, Identifiable {
    case unionPay
    case visa
    case mastercard
    case amex
    case jcb
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .unionPay: return "银联"
        case .visa: return "Visa"
        case .mastercard: return "Mastercard"
        case .amex: return "Amex"
        case .jcb: return "JCB"
        case .other: return "其他"
        }
    }

    var shortBadge: String {
        switch self {
        case .unionPay: return "UnionPay"
        case .visa: return "VISA"
        case .mastercard: return "MC"
        case .amex: return "AMEX"
        case .jcb: return "JCB"
        case .other: return "CARD"
        }
    }
}

enum SpendingCategory: String, Codable, CaseIterable, Identifiable {
    case dining
    case shopping
    case transport
    case daily
    case entertainment
    case utilities
    case billSummary
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dining: return "餐饮"
        case .shopping: return "购物"
        case .transport: return "出行"
        case .daily: return "日用"
        case .entertainment: return "娱乐"
        case .utilities: return "缴费"
        case .billSummary: return "账单汇总"
        case .other: return "其他"
        }
    }

    var systemImage: String {
        switch self {
        case .dining: return "fork.knife"
        case .shopping: return "bag.fill"
        case .transport: return "car.fill"
        case .daily: return "cart.fill"
        case .entertainment: return "gamecontroller.fill"
        case .utilities: return "bolt.fill"
        case .billSummary: return "doc.text.fill"
        case .other: return "ellipsis.circle.fill"
        }
    }
}

enum EntrySource: String, Codable, CaseIterable {
    case screenshotOCR
    case manual
    case monthlySummary

    var displayName: String {
        switch self {
        case .screenshotOCR: return "截图识别"
        case .manual: return "手动记录"
        case .monthlySummary: return "月度汇总"
        }
    }
}

enum TransactionType: String, Codable, CaseIterable, Identifiable {
    case expense
    case income
    case refund
    case repayment

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        case .refund: return "退款"
        case .repayment: return "还款"
        }
    }

    var isPositive: Bool {
        self != .expense
    }
}

final class BankCard: Identifiable, Hashable {
    var id: UUID
    var bankName: String
    var cardName: String
    var cardTypeRaw: String
    var networkRaw: String
    var lastFourDigits: String
    var expiryDisplay: String?
    var openingBranch: String
    var creditLimit: Decimal?
    var temporaryLimit: Decimal?
    var temporaryLimitExpiry: Date?
    var billingDay: Int?
    var dueDay: Int?
    var dueDaysAfterBilling: Int?
    var annualFeeAmount: Decimal?
    var annualFeeTargetSwipes: Int?
    var annualFeeCycleStartMonth: Int
    var themePresetId: String
    var customImageFilename: String?
    var customImageIsVertical: Bool?
    var displayVerticalAsHorizontal: Bool?
    var sortOrder: Int
    var isArchived: Bool
    var notes: String
    var createdAt: Date

    var records: [SpendingRecord]

    init(
        id: UUID = UUID(),
        bankName: String,
        cardName: String,
        cardType: CardType = .credit,
        network: CardNetwork = .unionPay,
        lastFourDigits: String,
        expiryDisplay: String? = nil,
        openingBranch: String = "",
        creditLimit: Decimal? = nil,
        temporaryLimit: Decimal? = nil,
        temporaryLimitExpiry: Date? = nil,
        billingDay: Int? = nil,
        dueDay: Int? = nil,
        dueDaysAfterBilling: Int? = nil,
        annualFeeAmount: Decimal? = nil,
        annualFeeTargetSwipes: Int? = nil,
        annualFeeCycleStartMonth: Int = 1,
        themePresetId: String = "cmb",
        customImageFilename: String? = nil,
        customImageIsVertical: Bool = false,
        displayVerticalAsHorizontal: Bool = false,
        sortOrder: Int = 0,
        isArchived: Bool = false,
        notes: String = "",
        createdAt: Date = Date(),
        records: [SpendingRecord] = []
    ) {
        self.id = id
        self.bankName = bankName
        self.cardName = cardName
        self.cardTypeRaw = cardType.rawValue
        self.networkRaw = network.rawValue
        self.lastFourDigits = lastFourDigits
        self.expiryDisplay = expiryDisplay
        self.openingBranch = openingBranch
        self.creditLimit = creditLimit
        self.temporaryLimit = temporaryLimit
        self.temporaryLimitExpiry = temporaryLimitExpiry
        self.billingDay = billingDay
        self.dueDay = dueDay
        self.dueDaysAfterBilling = dueDaysAfterBilling
        self.annualFeeAmount = annualFeeAmount
        self.annualFeeTargetSwipes = annualFeeTargetSwipes
        self.annualFeeCycleStartMonth = min(max(annualFeeCycleStartMonth, 1), 12)
        self.themePresetId = themePresetId
        self.customImageFilename = customImageFilename
        self.customImageIsVertical = customImageIsVertical
        self.displayVerticalAsHorizontal = displayVerticalAsHorizontal
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.notes = notes
        self.createdAt = createdAt
        self.records = records
    }

    var cardType: CardType {
        get { CardType(rawValue: cardTypeRaw) ?? .credit }
        set { cardTypeRaw = newValue.rawValue }
    }

    var network: CardNetwork {
        get { CardNetwork(rawValue: networkRaw) ?? .unionPay }
        set { networkRaw = newValue.rawValue }
    }

    var displayTitle: String {
        let trimmed = cardName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? bankName : "\(bankName) \(trimmed)"
    }

    var isTemporaryLimitActive: Bool {
        guard let temp = temporaryLimit, temp > 0 else { return false }
        guard let expiry = temporaryLimitExpiry else { return true }
        return expiry >= Calendar.current.startOfDay(for: Date())
    }

    var effectiveCreditLimit: Decimal? {
        if isTemporaryLimitActive, let temp = temporaryLimit {
            return max(creditLimit ?? 0, temp)
        }
        return creditLimit
    }

    var isVerticalFace: Bool {
        get { customImageIsVertical ?? false }
        set { customImageIsVertical = newValue }
    }

    var shouldDisplayAsHorizontal: Bool {
        get { displayVerticalAsHorizontal ?? false }
        set { displayVerticalAsHorizontal = newValue }
    }

    static func == (lhs: BankCard, rhs: BankCard) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

final class SpendingRecord: Identifiable, Hashable {
    var id: UUID
    weak var card: BankCard?
    var amountCents: Int64
    var date: Date
    var merchant: String
    var categoryRaw: String
    var entrySourceRaw: String
    var transactionTypeRaw: String?
    var sortOrder: Int?
    var swipeCount: Int
    var isRefund: Bool
    var notes: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        card: BankCard? = nil,
        amount: Decimal,
        date: Date = Date(),
        merchant: String,
        category: SpendingCategory = .other,
        entrySource: EntrySource = .manual,
        transactionType: TransactionType? = nil,
        sortOrder: Int? = nil,
        swipeCount: Int? = nil,
        isRefund: Bool = false,
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.card = card
        self.amountCents = SpendingRecord.decimalToCents(amount)
        self.date = date
        self.merchant = merchant
        self.categoryRaw = category.rawValue
        self.entrySourceRaw = entrySource.rawValue
        let resolvedType = transactionType ?? (isRefund ? .refund : .expense)
        self.transactionTypeRaw = resolvedType.rawValue
        self.sortOrder = sortOrder
        self.isRefund = (resolvedType == .refund)
        if let swipeCount {
            self.swipeCount = max(0, swipeCount)
        } else {
            self.swipeCount = (resolvedType == .expense) ? 1 : 0
        }
        self.notes = notes
        self.createdAt = createdAt
    }

    var amount: Decimal {
        get { Decimal(amountCents) / 100 }
        set { amountCents = SpendingRecord.decimalToCents(newValue) }
    }

    static func decimalToCents(_ value: Decimal) -> Int64 {
        var scaled = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    var category: SpendingCategory {
        get { SpendingCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var entrySource: EntrySource {
        get { EntrySource(rawValue: entrySourceRaw) ?? .manual }
        set { entrySourceRaw = newValue.rawValue }
    }

    var transactionType: TransactionType {
        get {
            if let raw = transactionTypeRaw, let t = TransactionType(rawValue: raw) {
                return t
            }
            return isRefund ? .refund : .expense
        }
        set {
            transactionTypeRaw = newValue.rawValue
            isRefund = (newValue == .refund)
        }
    }

    var expenseAmount: Decimal {
        transactionType == .expense ? amount : 0
    }

    var incomeAmount: Decimal {
        transactionType.isPositive ? amount : 0
    }

    var signedAmount: Decimal {
        transactionType == .expense ? amount : -amount
    }

    /// Default display ordering:
    /// 1. Newly imported/added records (`sortOrder == nil`) appear above previously manually reordered ones.
    /// 2. Manually reordered records follow ascending `sortOrder`.
    /// 3. Otherwise sorted by `date` descending (newest first), then `createdAt` descending (most recently imported first).
    static func compareDisplayOrder(_ lhs: SpendingRecord, _ rhs: SpendingRecord) -> Bool {
        switch (lhs.sortOrder, rhs.sortOrder) {
        case let (lo?, ro?) where lo != ro:
            return lo < ro
        case (nil, .some):
            return true
        case (.some, nil):
            return false
        default:
            if lhs.date != rhs.date {
                return lhs.date > rhs.date
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    static func == (lhs: SpendingRecord, rhs: SpendingRecord) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

enum ReminderScheduleType: String, Codable, CaseIterable, Identifiable {
    case weekly
    case monthly
    case yearly
    case once

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .weekly: return "每周"
        case .monthly: return "每月"
        case .yearly: return "每年"
        case .once: return "单次"
        }
    }
}

final class CardReminder: Identifiable, Hashable {
    var id: UUID
    var title: String
    var detail: String
    var bankName: String
    var cardId: UUID?
    var scheduleTypeRaw: String
    var weekday: Int
    var dayOfMonth: Int
    var monthOfYear: Int
    var onceDate: Date?
    var hour: Int
    var minute: Int
    var isEnabled: Bool
    var targetCount: Int
    var completedCount: Int
    var spendingTargetCents: Int64?
    var templateId: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        detail: String = "",
        bankName: String = "",
        cardId: UUID? = nil,
        scheduleType: ReminderScheduleType = .monthly,
        weekday: Int = 6,
        dayOfMonth: Int = 1,
        monthOfYear: Int = 1,
        onceDate: Date? = nil,
        hour: Int = 9,
        minute: Int = 58,
        isEnabled: Bool = true,
        targetCount: Int = 0,
        completedCount: Int = 0,
        spendingTargetAmount: Decimal? = nil,
        templateId: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.bankName = bankName
        self.cardId = cardId
        self.scheduleTypeRaw = scheduleType.rawValue
        self.weekday = min(max(weekday, 1), 7)
        self.dayOfMonth = min(max(dayOfMonth, 1), 28)
        self.monthOfYear = min(max(monthOfYear, 1), 12)
        self.onceDate = onceDate
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
        self.isEnabled = isEnabled
        self.targetCount = max(0, targetCount)
        self.completedCount = max(0, completedCount)
        self.spendingTargetCents = spendingTargetAmount.map { SpendingRecord.decimalToCents($0) }
        self.templateId = templateId
        self.createdAt = createdAt
    }

    var scheduleType: ReminderScheduleType {
        get { ReminderScheduleType(rawValue: scheduleTypeRaw) ?? .monthly }
        set { scheduleTypeRaw = newValue.rawValue }
    }

    var spendingTargetAmount: Decimal? {
        get { spendingTargetCents.map { Decimal($0) / 100 } }
        set { spendingTargetCents = newValue.map { SpendingRecord.decimalToCents($0) } }
    }

    var scheduleDescription: String {
        let timeText = String(format: "%02d:%02d", hour, minute)
        switch scheduleType {
        case .weekly:
            let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let dayName = (1...7).contains(weekday) ? names[weekday] : "周五"
            return "每\(dayName) \(timeText)"
        case .monthly:
            return "每月 \(dayOfMonth) 日 \(timeText)"
        case .yearly:
            return "每年 \(monthOfYear)月\(dayOfMonth)日 \(timeText)"
        case .once:
            if let onceDate {
                return "\(onceDate.formatted(date: .abbreviated, time: .omitted)) \(timeText)"
            }
            return "单次提醒 \(timeText)"
        }
    }

    static func == (lhs: CardReminder, rhs: CardReminder) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
