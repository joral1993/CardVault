import SwiftUI

struct ManualRecordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: VaultStore

    private var allCards: [BankCard] {
        store.cards.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.createdAt > $1.createdAt
        }
    }

    let preselectedCard: BankCard?
    let editingRecord: SpendingRecord?

    @State private var isMonthlySummary = false
    @State private var selectedCardId: UUID?
    @State private var amountText = ""
    @State private var merchant = ""
    @State private var date = Date()
    @State private var category: SpendingCategory = .dining
    @State private var transactionType: TransactionType = .expense
    @State private var summarySwipeCount = 1
    @State private var notes = ""

    init(preselectedCard: BankCard? = nil, editingRecord: SpendingRecord? = nil) {
        self.preselectedCard = preselectedCard
        self.editingRecord = editingRecord
    }

    private var activeCards: [BankCard] {
        allCards.filter { !$0.isArchived }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("录入方式", selection: $isMonthlySummary) {
                        Text("单笔消费").tag(false)
                        Text("月度账单汇总").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isMonthlySummary) { isSummary in
                        if isSummary {
                            category = .billSummary
                            if merchant.isEmpty {
                                let comps = Calendar.current.dateComponents([.month], from: date)
                                merchant = "\(comps.month ?? 1)月账单汇总"
                            }
                        }
                    }
                }

                Section("消费信息") {
                    Picker("归属卡片", selection: $selectedCardId) {
                        ForEach(selectableCards) { card in
                            Text("\(card.displayTitle) (\(card.lastFourDigits))").tag(Optional(card.id))
                        }
                    }

                    TextField("金额（元）", text: $amountText)
                        .keyboardType(.decimalPad)

                    TextField(isMonthlySummary ? "摘要（如：12月账单汇总）" : "商户 / 摘要（如：星巴克）", text: $merchant)

                    DatePicker("日期与时间", selection: $date, displayedComponents: [.date, .hourAndMinute])

                    Picker("分类", selection: $category) {
                        ForEach(SpendingCategory.allCases) { cat in
                            Text(cat.displayName).tag(cat)
                        }
                    }

                    if isMonthlySummary {
                        Stepper("计入免年费刷卡笔数：\(summarySwipeCount) 笔", value: $summarySwipeCount, in: 0...50)
                    } else {
                        Picker("交易类型", selection: $transactionType) {
                            ForEach(TransactionType.allCases) { type in
                                Text(type.displayName).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section("备注") {
                    TextField("可选备注", text: $notes)
                }
            }
            .navigationTitle(editingRecord != nil ? "编辑收支记录" : (isMonthlySummary ? "补录月度汇总" : "手动记一笔"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveRecord() }
                        .disabled(parsedAmount == nil || selectedCardId == nil)
                }
            }
            .onAppear {
                if let rec = editingRecord {
                    isMonthlySummary = (rec.entrySource == .monthlySummary)
                    selectedCardId = rec.card?.id ?? activeCards.first?.id
                    amountText = "\(rec.amount)"
                    merchant = rec.merchant
                    date = rec.date
                    category = rec.category
                    transactionType = rec.transactionType
                    summarySwipeCount = rec.swipeCount
                    notes = rec.notes
                } else if let pre = preselectedCard, !pre.isArchived {
                    selectedCardId = pre.id
                } else {
                    selectedCardId = activeCards.first?.id
                }
            }
        }
    }

    private var selectableCards: [BankCard] {
        if let recCard = editingRecord?.card, recCard.isArchived {
            return [recCard] + activeCards
        }
        return activeCards
    }

    private var parsedAmount: Decimal? {
        guard let dec = Decimal(string: amountText.trimmingCharacters(in: .whitespacesAndNewlines)), dec > 0 else {
            return nil
        }
        return dec
    }

    private func saveRecord() {
        guard let amount = parsedAmount,
              let cardId = selectedCardId,
              let card = selectableCards.first(where: { $0.id == cardId }) else { return }

        let finalMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedType: TransactionType = isMonthlySummary ? .expense : transactionType

        if let rec = editingRecord {
            if rec.card?.id != card.id {
                rec.card?.records.removeAll { $0.id == rec.id }
                rec.card = card
                if !card.records.contains(where: { $0.id == rec.id }) {
                    card.records.append(rec)
                }
            }
            rec.amount = amount
            rec.date = date
            rec.merchant = finalMerchant.isEmpty ? "消费记录" : finalMerchant
            rec.category = category
            rec.transactionType = resolvedType
            rec.swipeCount = isMonthlySummary ? summarySwipeCount : (resolvedType == .expense ? 1 : 0)
            rec.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            store.save()
        } else {
            let record = SpendingRecord(
                card: card,
                amount: amount,
                date: date,
                merchant: finalMerchant.isEmpty ? (isMonthlySummary ? "月度账单汇总" : "消费记录") : finalMerchant,
                category: category,
                entrySource: isMonthlySummary ? .monthlySummary : .manual,
                transactionType: resolvedType,
                swipeCount: isMonthlySummary ? summarySwipeCount : (resolvedType == .expense ? 1 : 0),
                isRefund: resolvedType == .refund,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            store.addRecord(record, to: card)
        }
        dismiss()
    }
}
