import SwiftData
import SwiftUI

struct CardMonthlyDetailView: View {
    @Environment(\.modelContext) private var modelContext

    let card: BankCard
    let year: Int
    let month: Int

    @State private var editingRecord: SpendingRecord?
    @State private var isReorderingRecords = false

    private var monthRecords: [SpendingRecord] {
        let interval = SpendingStatsEngine.monthInterval(year: year, month: month)
        return card.records
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .sorted(by: SpendingRecord.compareDisplayOrder)
    }

    private var hasManualRecordOrder: Bool {
        monthRecords.contains { $0.sortOrder != nil }
    }

    private var expenseTotal: Decimal {
        monthRecords.reduce(Decimal.zero) { $0 + $1.expenseAmount }
    }

    private var refundTotal: Decimal {
        monthRecords.reduce(Decimal.zero) { $0 + ($1.transactionType == .refund ? $1.amount : 0) }
    }

    private var netSpendTotal: Decimal {
        max(Decimal.zero, expenseTotal - refundTotal)
    }

    private var incomeTotal: Decimal {
        monthRecords.reduce(Decimal.zero) { $0 + $1.incomeAmount }
    }

    var body: some View {
        List {
            Section {
                CardFaceView(card: card, monthlySpendText: CurrencyFormatter.rmb(netSpendTotal))
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    .listRowBackground(Color.clear)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本月实付（去退款）").font(.caption).foregroundStyle(.secondary)
                        Text("-\(CurrencyFormatter.rmb(netSpendTotal))")
                            .font(.headline.monospacedDigit())
                        if refundTotal > 0 {
                            Text("已扣退款 \(CurrencyFormatter.rmb(refundTotal))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("本月收入 / 入账").font(.caption).foregroundStyle(.secondary)
                        Text("+\(CurrencyFormatter.rmb(incomeTotal))")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.green)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section {
                if monthRecords.isEmpty {
                    Text("本月暂无消费记录")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(monthRecords) { rec in
                        Button {
                            editingRecord = rec
                        } label: {
                            HStack {
                                Image(systemName: rec.category.systemImage)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(rec.merchant).font(.subheadline)
                                        if rec.transactionType != .expense {
                                            Text(rec.transactionType.displayName)
                                                .font(.caption2)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(
                                                    (rec.transactionType == .repayment ? Color.blue : Color.green).opacity(0.15),
                                                    in: Capsule()
                                                )
                                                .foregroundStyle(rec.transactionType == .repayment ? .blue : .green)
                                        }
                                    }
                                    Text("\(rec.date.formatted(date: .abbreviated, time: .shortened)) · \(rec.category.displayName) · \(rec.entrySource.displayName)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(rec.transactionType.isPositive ? "+\(CurrencyFormatter.rmb(rec.amount))" : "-\(CurrencyFormatter.rmb(rec.amount))")
                                    .font(.subheadline.monospacedDigit().bold())
                                    .foregroundStyle(rec.transactionType == .repayment ? .blue : (rec.transactionType.isPositive ? .green : .primary))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            modelContext.delete(monthRecords[idx])
                        }
                        try? modelContext.save()
                    }
                    .onMove(perform: moveMonthRecords)
                }
            } header: {
                HStack(spacing: 12) {
                    Text("\(year)年\(month)月收支明细（共 \(monthRecords.count) 笔）")
                    Spacer()
                    if hasManualRecordOrder && !isReorderingRecords {
                        Button("按日期排序") {
                            resetMonthRecordsOrder()
                        }
                        .font(.caption)
                    }
                    if monthRecords.count > 1 {
                        Button(isReorderingRecords ? "完成" : "调整顺序") {
                            withAnimation { isReorderingRecords.toggle() }
                        }
                        .font(.caption.weight(isReorderingRecords ? .bold : .regular))
                    }
                }
            }
        }
        .environment(\.editMode, .constant(isReorderingRecords ? .active : .inactive))
        .navigationTitle("\(card.displayTitle) · \(month)月")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingRecord) { rec in
            ManualRecordSheet(editingRecord: rec)
        }
    }

    private func resetMonthRecordsOrder() {
        withAnimation {
            for rec in monthRecords {
                rec.sortOrder = nil
            }
            try? modelContext.save()
        }
    }

    private func moveMonthRecords(from source: IndexSet, to destination: Int) {
        var reordered = monthRecords
        reordered.move(fromOffsets: source, toOffset: destination)
        for (idx, rec) in reordered.enumerated() {
            rec.sortOrder = idx
        }
        try? modelContext.save()
    }
}
