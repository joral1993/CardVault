import Charts
import SwiftData
import SwiftUI

struct StatsView: View {
    @Query private var allCards: [BankCard]
    @Query private var allRecords: [SpendingRecord]

    @State private var selectedYear: Int
    @State private var selectedMonth: Int
    @State private var groupByBank = false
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

    private var monthTotal: Decimal {
        cardTotals.reduce(Decimal.zero) { $0 + $1.totalAmount }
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
                    HStack {
                        Button { shiftMonth(-1) } label: {
                            Image(systemName: "chevron.left.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        VStack(spacing: 4) {
                            Text("\(selectedYear)年\(selectedMonth)月总消费")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(CurrencyFormatter.rmb(monthTotal))
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }

                        Spacer()

                        Button { shiftMonth(1) } label: {
                            Image(systemName: "chevron.right.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 8)
                }

                Section("近 6 个月消费趋势") {
                    Chart(trendPoints) { point in
                        BarMark(
                            x: .value("月份", point.label),
                            y: .value("金额", NSDecimalNumber(decimal: max(0, point.totalAmount)).doubleValue)
                        )
                        .foregroundStyle(
                            point.year == selectedYear && point.month == selectedMonth
                                ? Color.accentColor
                                : Color.accentColor.opacity(0.35)
                        )
                        .cornerRadius(6)
                    }
                    .frame(height: 160)
                    .padding(.vertical, 6)
                }

                Section {
                    Picker("统计维度", selection: $groupByBank) {
                        Text("按卡片统计").tag(false)
                        Text("按银行汇总").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if cardTotals.isEmpty {
                        Text("\(selectedYear)年\(selectedMonth)月暂无消费记录")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else if groupByBank {
                        ForEach(bankTotals) { bank in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bank.bankName).font(.headline)
                                    Text("\(bank.cardCount) 张卡 · \(bank.recordCount) 笔记录")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(CurrencyFormatter.rmb(bank.totalAmount))
                                    .font(.headline.monospacedDigit())
                            }
                        }
                    } else {
                        Chart(cardTotals.prefix(8)) { item in
                            BarMark(
                                x: .value("消费", NSDecimalNumber(decimal: max(0, item.totalAmount)).doubleValue),
                                y: .value("卡片", "\(item.card.displayTitle)(\(item.card.lastFourDigits))")
                            )
                            .foregroundStyle(BankPresets.preset(for: item.card.themePresetId).gradient)
                            .cornerRadius(5)
                        }
                        .frame(height: CGFloat(max(120, min(cardTotals.count, 8) * 34)))
                        .padding(.vertical, 4)

                        ForEach(cardTotals) { item in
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
                                    Text(CurrencyFormatter.rmb(item.totalAmount))
                                        .font(.subheadline.monospacedDigit().bold())
                                }
                            }
                        }
                    }
                } header: {
                    Text("月度消费明细")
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
