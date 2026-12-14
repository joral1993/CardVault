import Foundation

struct CardSpendingSummary: Identifiable {
    let id: UUID
    let card: BankCard
    let totalAmount: Decimal
    let recordCount: Int
    let records: [SpendingRecord]
}

struct BankSpendingSummary: Identifiable {
    let id: String
    let bankName: String
    let totalAmount: Decimal
    let cardCount: Int
    let recordCount: Int
}

struct MonthlyTrendPoint: Identifiable {
    let id: String
    let year: Int
    let month: Int
    let label: String
    let totalAmount: Decimal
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
            let total = cardRecords.reduce(Decimal.zero) { $0 + $1.signedAmount }
            let sorted = cardRecords.sorted { $0.date > $1.date }
            results.append(
                CardSpendingSummary(
                    id: card.id,
                    card: card,
                    totalAmount: total,
                    recordCount: cardRecords.count,
                    records: sorted
                )
            )
        }

        return results.sorted { $0.totalAmount > $1.totalAmount }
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
                totalAmount: items.reduce(Decimal.zero) { $0 + $1.totalAmount },
                cardCount: items.count,
                recordCount: items.reduce(0) { $0 + $1.recordCount }
            )
        }.sorted { $0.totalAmount > $1.totalAmount }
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
            let total = records
                .filter { $0.date >= interval.start && $0.date < interval.end }
                .reduce(Decimal.zero) { $0 + $1.signedAmount }
            return MonthlyTrendPoint(
                id: "\(ym.year)-\(ym.month)",
                year: ym.year,
                month: ym.month,
                label: "\(ym.month)月",
                totalAmount: total
            )
        }
    }

    static func cycleTotal(records: [SpendingRecord], in interval: DateInterval) -> Decimal {
        records
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .reduce(Decimal.zero) { $0 + $1.signedAmount }
    }
}
