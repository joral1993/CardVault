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
    @State private var searchText = ""
    @State private var isGridMode = false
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

    private var filteredCards: [BankCard] {
        allCards.filter { card in
            switch filterScope {
            case .all:
                if card.isArchived { return false }
            case .credit:
                if card.isArchived || card.cardType != .credit { return false }
            case .debit:
                if card.isArchived || card.cardType != .debit { return false }
            case .archived:
                if !card.isArchived { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return card.bankName.lowercased().contains(q)
                || card.cardName.lowercased().contains(q)
                || card.lastFourDigits.contains(q)
                || card.openingBranch.lowercased().contains(q)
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

                if filteredCards.isEmpty {
                    emptyStateView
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation { isGridMode.toggle() }
                    } label: {
                        Image(systemName: isGridMode ? "rectangle.stack.fill" : "square.grid.2x2")
                    }
                    .accessibilityLabel("切换卡册视图")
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
