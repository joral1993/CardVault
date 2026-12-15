import PhotosUI
import SwiftUI
import UIKit

struct ScreenshotImportView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: VaultStore

    private var allCards: [BankCard] {
        store.cards.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.createdAt > $1.createdAt
        }
    }

    private var existingRecords: [SpendingRecord] {
        store.records
    }

    let defaultCard: BankCard?

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var drafts: [ParsedTransactionDraft] = []
    @State private var globalCardId: UUID?
    @State private var isProcessing = false
    @State private var statusMessage: String?

    init(defaultCard: BankCard? = nil) {
        self.defaultCard = defaultCard
    }

    private var activeCards: [BankCard] {
        allCards.filter { !$0.isArchived }
    }

    private var selectedDraftCount: Int {
        drafts.filter(\.isSelected).count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if activeCards.isEmpty {
                    EmptyStateView(
                        "请先添加银行卡",
                        systemImage: "creditcard.trianglebadge.exclamationmark",
                        description: "截图识别出的消费记录需要归属到某张卡片下，请先在「卡册」中添加至少一张卡。"
                    )
                } else {
                    List {
                        Section {
                            PhotosPicker(
                                selection: $selectedPhotoItems,
                                maxSelectionCount: 5,
                                matching: .images
                            ) {
                                HStack {
                                    Image(systemName: "photo.stack.fill")
                                        .font(.title2)
                                        .foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(drafts.isEmpty ? "从相册选择账单 / 支付截图" : "重新选择截图（最多 5 张）")
                                            .font(.headline)
                                        Text("纯本地 Apple Vision 中文 OCR，不联网、不上传图片")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                            }

                            Picker("归属卡片", selection: $globalCardId) {
                                Text("自动匹配（按卡号/银行名）").tag(Optional<UUID>.none)
                                ForEach(activeCards) { card in
                                    Text("\(card.displayTitle) (\(card.lastFourDigits))").tag(Optional(card.id))
                                }
                            }
                            .onChange(of: globalCardId) { newId in
                                guard let newId else { return }
                                for idx in drafts.indices {
                                    drafts[idx].suggestedCardId = newId
                                }
                            }
                        }

                        if isProcessing {
                            Section {
                                HStack(spacing: 12) {
                                    ProgressView()
                                    Text("正在本地离线识别截图文字...")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if let statusMessage {
                            Section {
                                Text(statusMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if !drafts.isEmpty {
                            Section {
                                ForEach($drafts) { $draft in
                                    DraftRowEditor(
                                        draft: $draft,
                                        cards: activeCards,
                                        fallbackCardId: globalCardId ?? activeCards.first?.id
                                    )
                                }
                                .onDelete { offsets in
                                    drafts.remove(atOffsets: offsets)
                                }
                            } header: {
                                HStack {
                                    Text("识别结果（已选 \(selectedDraftCount) / \(drafts.count) 笔）")
                                    Spacer()
                                    Button("新增一条") {
                                        drafts.append(
                                            ParsedTransactionDraft(
                                                amount: 0,
                                                date: Date(),
                                                merchant: "手动补充",
                                                suggestedCardId: globalCardId ?? defaultCard?.id ?? activeCards.first?.id
                                            )
                                        )
                                    }
                                    .font(.caption)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("截图离线记账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认入账 (\(selectedDraftCount))") {
                        commitSelectedDrafts()
                    }
                    .disabled(selectedDraftCount == 0 || activeCards.isEmpty)
                }
            }
            .onAppear {
                if globalCardId == nil, let def = defaultCard, !def.isArchived {
                    globalCardId = def.id
                }
            }
            .onChange(of: selectedPhotoItems) { newItems in
                guard !newItems.isEmpty else { return }
                Task { await processPhotos(newItems) }
            }
        }
    }

    private func processPhotos(_ items: [PhotosPickerItem]) async {
        isProcessing = true
        statusMessage = nil
        var parsedAll: [ParsedTransactionDraft] = []

        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                continue
            }
            do {
                let blocks = try await VisionOCRService.recognizeTextBlocks(from: image)
                let fallback = globalCardId ?? (defaultCard?.isArchived == false ? defaultCard?.id : nil) ?? activeCards.first?.id
                let parsed = ScreenshotBillParser.parse(
                    blocks: blocks,
                    cards: allCards,
                    existingRecords: existingRecords,
                    forcedCardId: globalCardId,
                    fallbackCardId: fallback,
                    existingDrafts: parsedAll
                )
                parsedAll.append(contentsOf: parsed)
            } catch {
                statusMessage = "识别时出现错误：\(error.localizedDescription)"
            }
        }

        drafts = parsedAll
        if parsedAll.isEmpty {
            statusMessage = "未从截图中识别出包含金额的交易条目。可尝试更换更清晰的账单截图，或使用「手动记一笔」。"
        }
        isProcessing = false
    }

    private func commitSelectedDrafts() {
        let cardMap = Dictionary(uniqueKeysWithValues: activeCards.map { ($0.id, $0) })
        let validDefault = (defaultCard?.isArchived == false) ? defaultCard : nil
        let fallbackCard = (globalCardId.flatMap { cardMap[$0] }) ?? validDefault ?? activeCards.first

        let selectedDrafts = drafts.filter { $0.isSelected && $0.amount > 0 }
        let batchNow = Date()
        let total = selectedDrafts.count

        for (index, draft) in selectedDrafts.enumerated() {
            guard let targetCard = draft.suggestedCardId.flatMap({ cardMap[$0] }) ?? fallbackCard else { continue }
            let record = SpendingRecord(
                card: targetCard,
                amount: draft.amount,
                date: draft.date,
                merchant: draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "消费记录" : draft.merchant,
                category: draft.category,
                entrySource: .screenshotOCR,
                transactionType: draft.transactionType,
                swipeCount: draft.transactionType == .expense ? 1 : 0,
                isRefund: draft.transactionType == .refund,
                createdAt: batchNow.addingTimeInterval(TimeInterval(total - index) * 0.001)
            )
            store.addRecord(record, to: targetCard)
        }
        dismiss()
    }
}

private struct DraftRowEditor: View {
    @Binding var draft: ParsedTransactionDraft
    let cards: [BankCard]
    let fallbackCardId: UUID?

    @State private var amountString: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    draft.isSelected.toggle()
                } label: {
                    Image(systemName: draft.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(draft.isSelected ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)

                TextField("商户 / 摘要", text: $draft.merchant)
                    .font(.subheadline.bold())

                Spacer()

                HStack(spacing: 2) {
                    Text(draft.transactionType.isPositive ? "+¥" : "-¥")
                        .foregroundStyle(amountColor)
                    TextField("0.00", text: $amountString)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 78)
                        .foregroundStyle(amountColor)
                        .onChange(of: amountString) { newValue in
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                draft.amount = 0
                            } else if let dec = Decimal(string: trimmed) {
                                draft.amount = dec
                            }
                        }
                }
                .font(.subheadline.monospacedDigit().bold())
            }

            if draft.isPossibleDuplicate {
                Label("检测到同卡同时间同商户同金额记录，请确认是否重复", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            Picker("交易方向", selection: $draft.transactionType) {
                ForEach(TransactionType.allCases) { type in
                    Text(type.displayName).tag(type)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                DatePicker("", selection: $draft.date, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .scaleEffect(0.88, anchor: .leading)

                Spacer()

                Picker("分类", selection: $draft.category) {
                    ForEach(SpendingCategory.allCases) { cat in
                        Text(cat.displayName).tag(cat)
                    }
                }
                .labelsHidden()
            }

            Picker("归属卡片", selection: Binding(
                get: { draft.suggestedCardId ?? fallbackCardId },
                set: { draft.suggestedCardId = $0 }
            )) {
                ForEach(cards) { card in
                    Text("\(card.displayTitle) (\(card.lastFourDigits))").tag(Optional(card.id))
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
        .onAppear {
            amountString = "\(draft.amount)"
        }
    }

    private var amountColor: Color {
        switch draft.transactionType {
        case .expense: return .primary
        case .income, .refund: return .green
        case .repayment: return .blue
        }
    }
}
