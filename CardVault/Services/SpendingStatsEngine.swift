import Foundation

struct CardSpendingSummary: Identifiable {
    let id: UUID
    let card: BankCard
    let expenseTotal: Decimal
    let refundTotal: Decimal
    let incomeTotal: Decimal
    let recordCount: Int
    let records: [SpendingRecord]

    /// Real spending for the period after deducting refunds (excludes repayments & general income).
    var netSpendingTotal: Decimal {
        max(Decimal.zero, expenseTotal - refundTotal)
    }

    var totalAmount: Decimal { netSpendingTotal }
}

struct BankSpendingSummary: Identifiable {
    let id: String
    let bankName: String
    let expenseTotal: Decimal
    let refundTotal: Decimal
    let incomeTotal: Decimal
    let cardCount: Int
    let recordCount: Int

    var netSpendingTotal: Decimal {
        max(Decimal.zero, expenseTotal - refundTotal)
    }

    var totalAmount: Decimal { netSpendingTotal }
}

struct MonthlyTrendPoint: Identifiable {
    let id: String
    let year: Int
    let month: Int
    let label: String
    let expenseTotal: Decimal
    let incomeTotal: Decimal

    var totalAmount: Decimal { expenseTotal }
}

struct SpendingStatsEngine {
    static func monthInterval(year: Int, month: Int, calendar: Calendar = .current) -> DateInterval {
        let start = CreditCardCycleEngine.clampedDate(year: year, month: month, day: 1, calendar: calendar)
        let next = CreditCardCycleEngine.addMonths(1, to: (year, month))
        let end = CreditCardCycleEngine.clampedDate(year: next.year, month: next.month, day: 1, calendar: calendar)
        return DateInterval(start: start, end: end)
    }

    static func monthlyCardTotals(
        cards: [BankCard],
        records: [SpendingRecord],
        year: Int,
        month: Int,
        calendar: Calendar = .current
    ) -> [CardSpendingSummary] {
        let interval = monthInterval(year: year, month: month, calendar: calendar)
        let monthRecords = records.filter { $0.date >= interval.start && $0.date < interval.end }

        var grouped: [UUID: [SpendingRecord]] = [:]
        for rec in monthRecords {
            if let cardId = rec.card?.id {
                grouped[cardId, default: []].append(rec)
            }
        }

        let cardMap = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        var results: [CardSpendingSummary] = []

        for (cardId, cardRecords) in grouped {
            guard let card = cardMap[cardId] else { continue }
            let expense = cardRecords.reduce(Decimal.zero) { $0 + $1.expenseAmount }
            let refund = cardRecords.reduce(Decimal.zero) { $0 + ($1.transactionType == .refund ? $1.amount : 0) }
            let income = cardRecords.reduce(Decimal.zero) { $0 + $1.incomeAmount }
            let sorted = cardRecords.sorted(by: SpendingRecord.compareDisplayOrder)
            results.append(
                CardSpendingSummary(
                    id: card.id,
                    card: card,
                    expenseTotal: expense,
                    refundTotal: refund,
                    incomeTotal: income,
                    recordCount: cardRecords.count,
                    records: sorted
                )
            )
        }

        return results.sorted {
            if $0.netSpendingTotal != $1.netSpendingTotal {
                return $0.netSpendingTotal > $1.netSpendingTotal
            }
            return $0.incomeTotal > $1.incomeTotal
        }
    }

    static func monthlyBankTotals(cardTotals: [CardSpendingSummary]) -> [BankSpendingSummary] {
        var grouped: [String: [CardSpendingSummary]] = [:]
        for item in cardTotals {
            grouped[item.card.bankName, default: []].append(item)
        }
        return grouped.map { bankName, items in
            BankSpendingSummary(
                id: bankName,
                bankName: bankName,
                expenseTotal: items.reduce(Decimal.zero) { $0 + $1.expenseTotal },
                refundTotal: items.reduce(Decimal.zero) { $0 + $1.refundTotal },
                incomeTotal: items.reduce(Decimal.zero) { $0 + $1.incomeTotal },
                cardCount: items.count,
                recordCount: items.reduce(0) { $0 + $1.recordCount }
            )
        }.sorted {
            if $0.netSpendingTotal != $1.netSpendingTotal {
                return $0.netSpendingTotal > $1.netSpendingTotal
            }
            return $0.incomeTotal > $1.incomeTotal
        }
    }

    static func sixMonthTrend(
        records: [SpendingRecord],
        endingYear: Int,
        endingMonth: Int,
        calendar: Calendar = .current
    ) -> [MonthlyTrendPoint] {
        (-5...0).map { offset in
            let ym = CreditCardCycleEngine.addMonths(offset, to: (endingYear, endingMonth))
            let interval = monthInterval(year: ym.year, month: ym.month, calendar: calendar)
            let inMonth = records.filter { $0.date >= interval.start && $0.date < interval.end }
            let expense = inMonth.reduce(Decimal.zero) { $0 + $1.expenseAmount }
            let income = inMonth.reduce(Decimal.zero) { $0 + $1.incomeAmount }
            return MonthlyTrendPoint(
                id: "\(ym.year)-\(ym.month)",
                year: ym.year,
                month: ym.month,
                label: "\(ym.month)月",
                expenseTotal: expense,
                incomeTotal: income
            )
        }
    }

    static func cycleTotals(records: [SpendingRecord], in interval: DateInterval) -> (expense: Decimal, refund: Decimal, netSpend: Decimal, income: Decimal) {
        let filtered = records.filter { $0.date >= interval.start && $0.date < interval.end }
        let expense = filtered.reduce(Decimal.zero) { $0 + $1.expenseAmount }
        let refund = filtered.reduce(Decimal.zero) { $0 + ($1.transactionType == .refund ? $1.amount : 0) }
        let netSpend = max(Decimal.zero, expense - refund)
        let income = filtered.reduce(Decimal.zero) { $0 + $1.incomeAmount }
        return (expense, refund, netSpend, income)
    }

    static func monthlyNetSpending(
        for card: BankCard,
        records: [SpendingRecord],
        year: Int,
        month: Int,
        calendar: Calendar = .current
    ) -> Decimal {
        let interval = monthInterval(year: year, month: month, calendar: calendar)
        let cardRecords = records.filter { $0.card?.id == card.id }
        return cycleTotals(records: cardRecords, in: interval).netSpend
    }

    static func cycleTotal(records: [SpendingRecord], in interval: DateInterval) -> Decimal {
        cycleTotals(records: records, in: interval).netSpend
    }
}
