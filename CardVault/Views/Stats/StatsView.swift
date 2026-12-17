import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    @Query private var allCards: [BankCard]
    @Query private var allRecords: [SpendingRecord]

    @State private var selectedYear: Int
    @State private var selectedMonth: Int
    @State private var groupByBank = false
    @State private var chartShowsIncome = false
    @State private var showingOCRImport = false
    @State private var showingManualRecord = false

    init() {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        _selectedYear = State(initialValue: comps.year ?? 2026)
        _selectedMonth = State(initialValue: comps.month ?? 1)
    }

    private var cardTotals: [CardSpendingSummary] {
        SpendingStatsEngine.monthlyCardTotals(
            cards: allCards,
            records: allRecords,
            year: selectedYear,
            month: selectedMonth
        )
    }

    private var bankTotals: [BankSpendingSummary] {
        SpendingStatsEngine.monthlyBankTotals(cardTotals: cardTotals)
    }

    private var monthExpenseTotal: Decimal {
        cardTotals.reduce(Decimal.zero) { $0 + $1.netSpendingTotal }
    }

    private var monthRefundTotal: Decimal {
        cardTotals.reduce(Decimal.zero) { $0 + $1.refundTotal }
    }

    private var monthIncomeTotal: Decimal {
        cardTotals.reduce(Decimal.zero) { $0 + $1.incomeTotal }
    }

    private var sortedCardTotals: [CardSpendingSummary] {
        cardTotals.sorted {
            if chartShowsIncome {
                return $0.incomeTotal > $1.incomeTotal
            }
            return $0.netSpendingTotal > $1.netSpendingTotal
        }
    }

    private var sortedBankTotals: [BankSpendingSummary] {
        bankTotals.sorted {
            if chartShowsIncome {
                return $0.incomeTotal > $1.incomeTotal
            }
            return $0.netSpendingTotal > $1.netSpendingTotal
        }
    }

    private var trendPoints: [MonthlyTrendPoint] {
        SpendingStatsEngine.sixMonthTrend(
            records: allRecords,
            endingYear: selectedYear,
            endingMonth: selectedMonth
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 12) {
                        HStack {
                            Button { shiftMonth(-1) } label: {
                                Image(systemName: "chevron.left.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Text("\(selectedYear)年\(selectedMonth)月")
                                .font(.headline)

                            Spacer()

                            Button { shiftMonth(1) } label: {
                                Image(systemName: "chevron.right.circle.fill")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("本月净消费（去退款）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("-\(CurrencyFormatter.rmb(monthExpenseTotal))")
                                    .font(.title3.bold().monospacedDigit())
                                    .foregroundStyle(.primary)
                                if monthRefundTotal > 0 {
                                    Text("已扣退款 \(CurrencyFormatter.rmb(monthRefundTotal))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))

                            VStack(alignment: .leading, spacing: 4) {
                                Text("本月总收入 / 入账")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("+\(CurrencyFormatter.rmb(monthIncomeTotal))")
                                    .font(.title3.bold().monospacedDigit())
                                    .foregroundStyle(.green)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Picker("图表口径", selection: $chartShowsIncome) {
                        Text("支出统计").tag(false)
                        Text("收入 / 入账统计").tag(true)
                    }
                    .pickerStyle(.segmented)

                    Chart(trendPoints) { point in
                        let val = chartShowsIncome ? point.incomeTotal : point.expenseTotal
                        BarMark(
                            x: .value("月份", point.label),
                            y: .value("金额", NSDecimalNumber(decimal: max(0, val)).doubleValue)
                        )
                        .foregroundStyle(
                            point.year == selectedYear && point.month == selectedMonth
                                ? (chartShowsIncome ? Color.green : Color.accentColor)
                                : (chartShowsIncome ? Color.green : Color.accentColor).opacity(0.35)
                        )
                        .cornerRadius(6)
                    }
                    .frame(height: 160)
                    .padding(.vertical, 6)
                } header: {
                    Text(chartShowsIncome ? "近 6 个月收入趋势" : "近 6 个月支出趋势")
                }

                Section {
                    Picker("统计维度", selection: $groupByBank) {
                        Text("按卡片统计").tag(false)
                        Text("按银行汇总").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if cardTotals.isEmpty {
                        Text("\(selectedYear)年\(selectedMonth)月暂无收支记录")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else if groupByBank {
                        ForEach(sortedBankTotals) { bank in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bank.bankName).font(.headline)
                                    Text("\(bank.cardCount) 张卡 · \(bank.recordCount) 笔记录")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("实付 -\(CurrencyFormatter.rmb(bank.netSpendingTotal))")
                                        .font(.subheadline.monospacedDigit().bold())
                                    if bank.refundTotal > 0 {
                                        Text("已退 \(CurrencyFormatter.rmb(bank.refundTotal))")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    if bank.incomeTotal > 0 {
                                        Text("收 +\(CurrencyFormatter.rmb(bank.incomeTotal))")
                                            .font(.caption.monospacedDigit().bold())
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                        }
                    } else {
                        Chart(sortedCardTotals.prefix(8)) { item in
                            let val = chartShowsIncome ? item.incomeTotal : item.netSpendingTotal
                            BarMark(
                                x: .value("金额", NSDecimalNumber(decimal: max(0, val)).doubleValue),
                                y: .value("卡片", "\(item.card.displayTitle)(\(item.card.lastFourDigits))")
                            )
                            .foregroundStyle(BankPresets.preset(for: item.card.themePresetId).gradient)
                            .cornerRadius(5)
                        }
                        .frame(height: CGFloat(max(120, min(sortedCardTotals.count, 8) * 34)))
                        .padding(.vertical, 4)

                        ForEach(sortedCardTotals) { item in
                            NavigationLink {
                                CardMonthlyDetailView(
                                    card: item.card,
                                    year: selectedYear,
                                    month: selectedMonth
                                )
                            } label: {
                                HStack {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(BankPresets.preset(for: item.card.themePresetId).gradient)
                                        .frame(width: 28, height: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(item.card.displayTitle).font(.subheadline.bold())
                                            if item.card.isArchived {
                                                Text("已归档")
                                                    .font(.caption2)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(.secondary.opacity(0.2), in: Capsule())
                                            }
                                        }
                                        Text("尾号 \(item.card.lastFourDigits) · \(item.recordCount) 笔")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("实付 -\(CurrencyFormatter.rmb(item.netSpendingTotal))")
                                            .font(.subheadline.monospacedDigit().bold())
                                        if item.refundTotal > 0 {
                                            Text("已退 \(CurrencyFormatter.rmb(item.refundTotal))")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        if item.incomeTotal > 0 {
                                            Text("收 +\(CurrencyFormatter.rmb(item.incomeTotal))")
                                                .font(.caption.monospacedDigit().bold())
                                                .foregroundStyle(.green)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("月度收支明细")
                }
            }
            .navigationTitle("月度统计")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showingOCRImport = true } label: {
                        Image(systemName: "doc.viewfinder")
                    }
                    Button { showingManualRecord = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingOCRImport) {
                ScreenshotImportView()
            }
            .sheet(isPresented: $showingManualRecord) {
                ManualRecordSheet()
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        let ym = CreditCardCycleEngine.addMonths(delta, to: (selectedYear, selectedMonth))
        selectedYear = ym.year
        selectedMonth = ym.month
    }
}
