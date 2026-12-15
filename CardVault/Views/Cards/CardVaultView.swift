import SwiftData
import SwiftUI

enum CardFilterScope: String, CaseIterable, Identifiable {
    case all = "全部"
    case credit = "信用卡"
    case debit = "储蓄卡"
    case archived = "已归档"

    var id: String { rawValue }
}

struct CardVaultView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\BankCard.sortOrder), SortDescriptor(\BankCard.createdAt, order: .reverse)])
    private var allCards: [BankCard]
    @Query private var allRecords: [SpendingRecord]

    @State private var filterScope: CardFilterScope = .all
    @State private var selectedBankName: String? = nil
    @State private var searchText = ""
    @State private var isGridMode = false
    @State private var isReordering = false
    @State private var showingAddCard = false
    @State private var showingOCRImport = false

    private var currentYearMonth: (year: Int, month: Int) {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return (comps.year ?? 2026, comps.month ?? 1)
    }

    private var monthlySpendByCardId: [UUID: Decimal] {
        let ym = currentYearMonth
        let totals = SpendingStatsEngine.monthlyCardTotals(
            cards: allCards,
            records: allRecords,
            year: ym.year,
            month: ym.month
        )
        return Dictionary(uniqueKeysWithValues: totals.map { ($0.card.id, $0.totalAmount) })
    }

    private var scopedCards: [BankCard] {
        allCards.filter { card in
            switch filterScope {
            case .all:
                return !card.isArchived
            case .credit:
                return !card.isArchived && card.cardType == .credit
            case .debit:
                return !card.isArchived && card.cardType == .debit
            case .archived:
                return card.isArchived
            }
        }
    }

    private var availableBanks: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for card in scopedCards {
            let name = card.bankName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                counts[name, default: 0] += 1
            }
        }
        return counts
            .map { (name: $0.key, count: $0.value) }
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.name < $1.name
            }
    }

    private var filteredCards: [BankCard] {
        let bankOrderMap = Dictionary(uniqueKeysWithValues: availableBanks.enumerated().map { ($0.element.name, $0.offset) })
        let matched = scopedCards.filter { card in
            if let selectedBankName, card.bankName != selectedBankName {
                return false
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return card.bankName.lowercased().contains(q)
                || card.cardName.lowercased().contains(q)
                || card.lastFourDigits.contains(q)
                || card.openingBranch.lowercased().contains(q)
        }

        guard selectedBankName == nil else {
            return matched
        }

        // In "全部银行", group cards following the exact bank chip order (e.g. 农业银行 -> 工商银行 -> 建设银行...)
        return matched.sorted { lhs, rhs in
            let lBankRank = bankOrderMap[lhs.bankName.trimmingCharacters(in: .whitespacesAndNewlines)] ?? Int.max
            let rBankRank = bankOrderMap[rhs.bankName.trimmingCharacters(in: .whitespacesAndNewlines)] ?? Int.max
            if lBankRank != rBankRank {
                return lBankRank < rBankRank
            }
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("筛选", selection: $filterScope) {
                    ForEach(CardFilterScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .onChange(of: filterScope) { _, _ in
                    if let selected = selectedBankName, !availableBanks.contains(where: { $0.name == selected }) {
                        selectedBankName = nil
                    }
                }

                if !availableBanks.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            bankFilterChip(title: "全部银行", count: scopedCards.count, isSelected: selectedBankName == nil) {
                                withAnimation { selectedBankName = nil }
                            }
                            ForEach(availableBanks, id: \.name) { bank in
                                bankFilterChip(title: bank.name, count: bank.count, isSelected: selectedBankName == bank.name) {
                                    withAnimation {
                                        selectedBankName = (selectedBankName == bank.name) ? nil : bank.name
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                    }
                }

                if filteredCards.isEmpty {
                    emptyStateView
                } else if isReordering {
                    List {
                        Section {
                            ForEach(filteredCards) { card in
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(BankPresets.preset(for: card.themePresetId).gradient)
                                        .frame(width: 36, height: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.displayTitle).font(.subheadline.bold())
                                        Text("\(card.cardType.displayName) · 尾号 \(card.lastFourDigits)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                            .onMove(perform: moveFilteredCards)
                        } header: {
                            Text("按住右侧三条杠上下拖动调整卡片顺序")
                        }
                    }
                    .environment(\.editMode, .constant(.active))
                } else {
                    ScrollView {
                        if isGridMode {
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                                spacing: 12
                            ) {
                                ForEach(filteredCards) { card in
                                    NavigationLink {
                                        CardDetailView(card: card)
                                    } label: {
                                        CardFaceView(card: card, compact: true)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding()
                        } else {
                            LazyVStack(spacing: 16) {
                                ForEach(filteredCards) { card in
                                    let spend = monthlySpendByCardId[card.id]
                                    let spendText = spend.map { CurrencyFormatter.rmb($0) }
                                    NavigationLink {
                                        CardDetailView(card: card)
                                    } label: {
                                        CardFaceView(card: card, monthlySpendText: spendText)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding()
                        }
                    }
                }
            }
            .navigationTitle("卡册 (\(filteredCards.count))")
            .searchable(text: $searchText, prompt: "搜索银行、卡名、尾号")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        withAnimation {
                            isReordering = false
                            isGridMode.toggle()
                        }
                    } label: {
                        Image(systemName: isGridMode ? "rectangle.stack.fill" : "square.grid.2x2")
                    }
                    .accessibilityLabel("切换卡册视图")

                    if filteredCards.count > 1 {
                        Button {
                            withAnimation { isReordering.toggle() }
                        } label: {
                            Text(isReordering ? "完成" : "排序")
                                .font(.subheadline.weight(isReordering ? .bold : .regular))
                        }
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingOCRImport = true
                    } label: {
                        Label("截图记账", systemImage: "doc.viewfinder")
                    }

                    Button {
                        showingAddCard = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddCard) {
                CardFormView(card: nil)
            }
            .sheet(isPresented: $showingOCRImport) {
                ScreenshotImportView()
            }
        }
    }

    private func moveFilteredCards(from source: IndexSet, to destination: Int) {
        var reordered = filteredCards
        reordered.move(fromOffsets: source, toOffset: destination)

        // Update sortOrder across allCards preserving relative slots of the moved subset
        let movedIds = Set(reordered.map(\.id))
        var fullList = allCards
        var subsetIterator = reordered.makeIterator()
        for idx in fullList.indices {
            if movedIds.contains(fullList[idx].id), let next = subsetIterator.next() {
                fullList[idx] = next
            }
        }
        for (idx, card) in fullList.enumerated() {
            card.sortOrder = idx
        }
        try? modelContext.save()
    }

    private func bankFilterChip(title: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .opacity(isSelected ? 0.9 : 0.65)
            }
            .font(.caption.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                isSelected ? Color.accentColor : Color.secondary.opacity(0.14),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                filterScope == .archived ? "暂无已归档卡片" : "还没有收录卡片",
                systemImage: "creditcard"
            )
        } description: {
            Text(filterScope == .archived ? "归档或已销户的卡片会保存在这里，历史消费统计不会丢失。" : "点击右上角 + 添加你的第一张银行卡，支持自定义卡面与离线截图记账。")
        } actions: {
            if filterScope != .archived {
                Button("添加第一张卡") {
                    showingAddCard = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxHeight: .infinity)
    }
}
