import Foundation

struct CreditCardCycleEngine {
    static func clampedDate(year: Int, month: Int, day: Int, calendar: Calendar = .current) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        let firstOfMonth = calendar.date(from: comps) ?? Date()
        let maxDay = calendar.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 28
        comps.day = min(max(day, 1), maxDay)
        return calendar.startOfDay(for: calendar.date(from: comps) ?? firstOfMonth)
    }

    static func addMonths(_ delta: Int, to yearMonth: (year: Int, month: Int)) -> (year: Int, month: Int) {
        let total = (yearMonth.year * 12 + (yearMonth.month - 1)) + delta
        let newYear = Int(floor(Double(total) / 12.0))
        let newMonth = ((total % 12) + 12) % 12 + 1
        return (newYear, newMonth)
    }

    static func dueDate(
        forStatementOn statementDate: Date,
        billingDay: Int,
        dueDay: Int?,
        dueDaysAfterBilling: Int?,
        calendar: Calendar = .current
    ) -> Date? {
        let stmt = calendar.startOfDay(for: statementDate)
        if let after = dueDaysAfterBilling, after > 0 {
            return calendar.date(byAdding: .day, value: after, to: stmt)
        }
        guard let dueDay, dueDay >= 1 else { return nil }
        let comps = calendar.dateComponents([.year, .month], from: stmt)
        guard let y = comps.year, let m = comps.month else { return nil }
        if dueDay > billingDay {
            return clampedDate(year: y, month: m, day: dueDay, calendar: calendar)
        } else {
            let next = addMonths(1, to: (y, m))
            return clampedDate(year: next.year, month: next.month, day: dueDay, calendar: calendar)
        }
    }

    static func interestFreeDays(
        billingDay: Int,
        dueDay: Int?,
        dueDaysAfterBilling: Int?,
        on today: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let startToday = calendar.startOfDay(for: today)
        let comps = calendar.dateComponents([.year, .month], from: startToday)
        guard let y = comps.year, let m = comps.month else { return 0 }

        let thisBilling = clampedDate(year: y, month: m, day: billingDay, calendar: calendar)
        let targetStatement: Date
        if startToday <= thisBilling {
            targetStatement = thisBilling
        } else {
            let next = addMonths(1, to: (y, m))
            targetStatement = clampedDate(year: next.year, month: next.month, day: billingDay, calendar: calendar)
        }

        guard let due = dueDate(
            forStatementOn: targetStatement,
            billingDay: billingDay,
            dueDay: dueDay,
            dueDaysAfterBilling: dueDaysAfterBilling,
            calendar: calendar
        ) else {
            return 0
        }

        let days = calendar.dateComponents([.day], from: startToday, to: due).day ?? 0
        return max(0, days)
    }

    static func nextBillingDate(
        billingDay: Int,
        from today: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let startToday = calendar.startOfDay(for: today)
        let comps = calendar.dateComponents([.year, .month], from: startToday)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let thisMonthBilling = clampedDate(year: y, month: m, day: billingDay, calendar: calendar)
        if thisMonthBilling >= startToday {
            return thisMonthBilling
        }
        let next = addMonths(1, to: (y, m))
        return clampedDate(year: next.year, month: next.month, day: billingDay, calendar: calendar)
    }

    static func daysUntilNextBilling(
        billingDay: Int,
        from today: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        let startToday = calendar.startOfDay(for: today)
        let next = nextBillingDate(billingDay: billingDay, from: startToday, calendar: calendar)
        return max(0, calendar.dateComponents([.day], from: startToday, to: next).day ?? 0)
    }

    static func nextDueDate(
        billingDay: Int,
        dueDay: Int?,
        dueDaysAfterBilling: Int?,
        from today: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let startToday = calendar.startOfDay(for: today)
        let comps = calendar.dateComponents([.year, .month], from: startToday)
        guard let y = comps.year, let m = comps.month else { return nil }

        let candidates: [Date] = [-1, 0, 1].compactMap { offset in
            let ym = addMonths(offset, to: (y, m))
            let stmt = clampedDate(year: ym.year, month: ym.month, day: billingDay, calendar: calendar)
            return dueDate(
                forStatementOn: stmt,
                billingDay: billingDay,
                dueDay: dueDay,
                dueDaysAfterBilling: dueDaysAfterBilling,
                calendar: calendar
            )
        }
        return candidates.filter { $0 >= startToday }.min()
    }

    static func daysUntilNextDue(
        billingDay: Int,
        dueDay: Int?,
        dueDaysAfterBilling: Int?,
        from today: Date = Date(),
        calendar: Calendar = .current
    ) -> Int? {
        guard let next = nextDueDate(
            billingDay: billingDay,
            dueDay: dueDay,
            dueDaysAfterBilling: dueDaysAfterBilling,
            from: today,
            calendar: calendar
        ) else {
            return nil
        }
        let startToday = calendar.startOfDay(for: today)
        return max(0, calendar.dateComponents([.day], from: startToday, to: next).day ?? 0)
    }

    static func billingCycleRange(
        billingDay: Int,
        containing date: Date = Date(),
        calendar: Calendar = .current
    ) -> DateInterval {
        let startDay = calendar.startOfDay(for: date)
        let comps = calendar.dateComponents([.year, .month], from: startDay)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1

        let thisBilling = clampedDate(year: y, month: m, day: billingDay, calendar: calendar)
        let cycleStart: Date
        let cycleEndExclusive: Date

        if startDay <= thisBilling {
            let prev = addMonths(-1, to: (y, m))
            let prevBilling = clampedDate(year: prev.year, month: prev.month, day: billingDay, calendar: calendar)
            cycleStart = calendar.date(byAdding: .day, value: 1, to: prevBilling) ?? prevBilling
            cycleEndExclusive = calendar.date(byAdding: .day, value: 1, to: thisBilling) ?? thisBilling
        } else {
            let next = addMonths(1, to: (y, m))
            let nextBilling = clampedDate(year: next.year, month: next.month, day: billingDay, calendar: calendar)
            cycleStart = calendar.date(byAdding: .day, value: 1, to: thisBilling) ?? thisBilling
            cycleEndExclusive = calendar.date(byAdding: .day, value: 1, to: nextBilling) ?? nextBilling
        }

        return DateInterval(start: cycleStart, end: max(cycleStart, cycleEndExclusive))
    }

    static func annualFeeSwipeProgress(
        records: [SpendingRecord],
        cycleStartMonth: Int,
        targetSwipes: Int,
        on today: Date = Date(),
        calendar: Calendar = .current
    ) -> (completed: Int, target: Int) {
        let comps = calendar.dateComponents([.year, .month], from: today)
        let currentYear = comps.year ?? 2026
        let currentMonth = comps.month ?? 1
        let clampedStartMonth = min(max(cycleStartMonth, 1), 12)
        let startYear = currentMonth >= clampedStartMonth ? currentYear : (currentYear - 1)

        let cycleStart = clampedDate(year: startYear, month: clampedStartMonth, day: 1, calendar: calendar)
        let cycleEnd = clampedDate(year: startYear + 1, month: clampedStartMonth, day: 1, calendar: calendar)

        let completed = records
            .filter { $0.transactionType == .expense && $0.date >= cycleStart && $0.date < cycleEnd }
            .reduce(0) { $0 + max(0, $1.swipeCount) }

        return (completed, max(1, targetSwipes))
    }
}
