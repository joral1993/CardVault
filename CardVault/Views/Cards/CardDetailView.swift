import SwiftData
import SwiftUI
import UIKit

struct CardDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Bindable var card: BankCard

    @State private var showingEdit = false
    @State private var showingManualRecord = false
    @State private var showingOCRImport = false
    @State private var editingRecord: SpendingRecord?
    @State private var showingDeleteConfirm = false
    @State private var useBillingCycle = false
    @State private var isReorderingRecords = false

    @State private var unlockedSecret: CardSecretPayload?
    @State private var copiedToastText: String?

    private var currentPeriodInterval: DateInterval {
        if useBillingCycle, let billingDay = card.billingDay {
            return CreditCardCycleEngine.billingCycleRange(billingDay: billingDay)
        }
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return SpendingStatsEngine.monthInterval(year: comps.year ?? 2026, month: comps.month ?? 1)
    }

    private var periodRecords: [SpendingRecord] {
        let interval = currentPeriodInterval
        return card.records
            .filter { $0.date >= interval.start && $0.date < interval.end }
            .sorted(by: SpendingRecord.compareDisplayOrder)
    }

    private var hasManualRecordOrder: Bool {
        periodRecords.contains { $0.sortOrder != nil }
    }

    private var periodTotals: (expense: Decimal, refund: Decimal, netSpend: Decimal, income: Decimal) {
        SpendingStatsEngine.cycleTotals(records: card.records, in: currentPeriodInterval)
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    CardFaceView(card: card, monthlySpendText: CurrencyFormatter.rmb(periodTotals.netSpend))
                    Spacer()
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)

                if card.customImageFilename != nil && card.isVerticalFace {
                    Button {
                        withAnimation {
                            card.shouldDisplayAsHorizontal.toggle()
                            try? modelContext.save()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rotate.left")
                            Text(card.shouldDisplayAsHorizontal ? "切换为竖版展示" : "切换为横版展示")
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .listRowBackground(Color.clear)
                }

                if !card.isArchived {
                    HStack(spacing: 12) {
                        Button {
                            showingManualRecord = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                Text("记一笔")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            showingOCRImport = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.viewfinder")
                                Text("截图识图")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .listRowBackground(Color.clear)
                }
            }

            Section("敏感信息（面容 ID 保护）") {
                if let secret = unlockedSecret {
                    if let num = secret.fullCardNumber, !num.isEmpty {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("完整卡号").font(.caption).foregroundStyle(.secondary)
                                Text(num).font(.system(.body, design: .monospaced))
                            }
                            Spacer()
                            Button("复制") { copyText(num, label: "已复制完整卡号") }
                                .buttonStyle(.bordered)
                        }
                    }
                    if let cvv = secret.cvv, !cvv.isEmpty {
                        HStack {
                            Text("CVV / 安全码")
                            Spacer()
                            Text(cvv).font(.system(.body, design: .monospaced))
                            Button("复制") { copyText(cvv, label: "已复制 CVV") }
                                .buttonStyle(.bordered)
                        }
                    }
                    if let pin = secret.pinOrSecretNote, !pin.isEmpty {
                        LabeledContent("密码备注", value: pin)
                    }
                    if secret.isEmpty {
                        Text("暂未保存完整卡号或安全码，可在右上角「编辑」中补充。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("隐藏敏感信息") { unlockedSecret = nil }
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        Task {
                            let ok = await BiometricAuthService.shared.authenticate(reason: "验证身份以查看或复制完整卡号与安全码")
                            if ok {
                                unlockedSecret = KeychainSecretStore.shared.load(for: card.id) ?? CardSecretPayload()
                            }
                        }
                    } label: {
                        Label("验证面容 ID 查看 / 复制完整卡号", systemImage: "faceid")
                    }
                }
            }

            Section("卡片信息") {
                LabeledContent("银行", value: card.bankName)
                LabeledContent("卡种 / 卡组织", value: "\(card.cardType.displayName) · \(card.network.displayName)")
                if !card.openingBranch.isEmpty {
                    LabeledContent("开户行", value: card.openingBranch)
                }
                if let expiry = card.expiryDisplay {
                    LabeledContent("有效期", value: expiry)
                }
                if card.cardType == .credit {
                    if let limit = card.creditLimit {
                        LabeledContent("固定额度", value: CurrencyFormatter.rmb(limit))
                    }
                    if let temp = card.temporaryLimit {
                        HStack {
                            Text("临时额度")
                            Spacer()
                            Text(CurrencyFormatter.rmb(temp))
                            if !card.isTemporaryLimitActive {
                                Text("已过期")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.red.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                    if let bDay = card.billingDay {
                        let dueDesc = card.dueDaysAfterBilling.map { "账单日后 \($0) 天" }
                            ?? card.dueDay.map { "每月 \($0) 日" } ?? "未设置"
                        LabeledContent("账单日 / 还款日", value: "每月 \(bDay) 日 / \(dueDesc)")

                        let freeDays = CreditCardCycleEngine.interestFreeDays(
                            billingDay: bDay,
                            dueDay: card.dueDay,
                            dueDaysAfterBilling: card.dueDaysAfterBilling
                        )
                        LabeledContent("今日消费免息期", value: "\(freeDays) 天")
                    }
                    if let target = card.annualFeeTargetSwipes, target > 0 {
                        let progress = CreditCardCycleEngine.annualFeeSwipeProgress(
                            records: card.records,
                            cycleStartMonth: card.annualFeeCycleStartMonth,
                            targetSwipes: target
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("免年费刷卡进度")
                                Spacer()
                                Text("\(progress.completed) / \(progress.target) 笔")
                                    .foregroundStyle(progress.completed >= progress.target ? .green : .primary)
                            }
                            ProgressView(value: Double(min(progress.completed, progress.target)), total: Double(progress.target))
                                .tint(progress.completed >= progress.target ? .green : .accentColor)
                        }
                    }
                }
                if !card.notes.isEmpty {
                    Text(card.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if card.cardType == .credit && card.billingDay != nil {
                    Picker("统计周期", selection: $useBillingCycle) {
                        Text("本月（自然月）").tag(false)
                        Text("本期账单周期").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent(
                        useBillingCycle ? "本期实际消费（已去退款）" : "本月实际消费（已去退款）",
                        value: "-\(CurrencyFormatter.rmb(periodTotals.netSpend))"
                    )
                    .font(.headline)
                    if periodTotals.refund > 0 {
                        Text("原始支出 \(CurrencyFormatter.rmb(periodTotals.expense)) · 已扣退款 \(CurrencyFormatter.rmb(periodTotals.refund))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent(useBillingCycle ? "本期收入 / 入账" : "本月收入 / 入账", value: "+\(CurrencyFormatter.rmb(periodTotals.income))")
                    .font(.subheadline.bold())
                    .foregroundStyle(.green)

                if periodRecords.isEmpty {
                    Text("当前周期暂无消费记录")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(periodRecords) { rec in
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
                                    Text("\(rec.date.formatted(date: .abbreviated, time: .shortened)) · \(rec.entrySource.displayName)")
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
                            modelContext.delete(periodRecords[idx])
                        }
                        try? modelContext.save()
                    }
                    .onMove(perform: movePeriodRecords)
                }
            } header: {
                HStack(spacing: 12) {
                    Text("消费明细")
                    Spacer()
                    if hasManualRecordOrder && !isReorderingRecords {
                        Button("按日期排序") {
                            resetPeriodRecordsOrder()
                        }
                        .font(.caption)
                    }
                    if periodRecords.count > 1 {
                        Button(isReorderingRecords ? "完成" : "调整顺序") {
                            withAnimation { isReorderingRecords.toggle() }
                        }
                        .font(.caption.weight(isReorderingRecords ? .bold : .regular))
                    }
                }
            }

            Section {
                Button {
                    card.isArchived.toggle()
                    try? modelContext.save()
                    let latestCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? []
                    Task { await RepaymentNotificationService.rescheduleFromDefaults(cards: latestCards) }
                } label: {
                    Label(
                        card.isArchived ? "取消归档（恢复到卡册）" : "归档 / 标记已销户",
                        systemImage: card.isArchived ? "tray.and.arrow.up" : "archivebox"
                    )
                }

                Button(role: .destructive) {
                    showingDeleteConfirm = true
                } label: {
                    Label("彻底删除卡片与所有记录", systemImage: "trash")
                }
            }
        }
        .environment(\.editMode, .constant(isReorderingRecords ? .active : .inactive))
        .navigationTitle(card.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit) {
            CardFormView(card: card)
        }
        .sheet(isPresented: $showingManualRecord) {
            ManualRecordSheet(preselectedCard: card)
        }
        .sheet(isPresented: $showingOCRImport) {
            ScreenshotImportView(defaultCard: card)
        }
        .sheet(item: $editingRecord) { rec in
            ManualRecordSheet(editingRecord: rec)
        }
        .confirmationDialog("确定彻底删除这张卡片吗？", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            Button("删除卡片及名下所有消费记录", role: .destructive) {
                KeychainSecretStore.shared.delete(for: card.id)
                CardFaceStorage.shared.deleteImage(filename: card.customImageFilename)
                modelContext.delete(card)
                try? modelContext.save()
                let latestCards = (try? modelContext.fetch(FetchDescriptor<BankCard>())) ?? []
                Task { await RepaymentNotificationService.rescheduleFromDefaults(cards: latestCards) }
                dismiss()
            }
        } message: {
            Text("如果只是销卡但想保留历史消费统计，建议选择「归档」而不是删除。")
        }
        .overlay(alignment: .bottom) {
            if let toast = copiedToastText {
                Text(toast)
                    .font(.footnote.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func resetPeriodRecordsOrder() {
        withAnimation {
            for rec in periodRecords {
                rec.sortOrder = nil
            }
            try? modelContext.save()
        }
    }

    private func movePeriodRecords(from source: IndexSet, to destination: Int) {
        var reordered = periodRecords
        reordered.move(fromOffsets: source, toOffset: destination)
        for (idx, rec) in reordered.enumerated() {
            rec.sortOrder = idx
        }
        try? modelContext.save()
    }

    private func copyText(_ value: String, label: String) {
        UIPasteboard.general.string = value
        withAnimation { copiedToastText = label }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { copiedToastText = nil }
        }
    }
}
