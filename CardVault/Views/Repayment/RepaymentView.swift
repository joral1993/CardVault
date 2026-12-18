import SwiftData
import SwiftUI

enum ReminderTabMode: String, CaseIterable, Identifiable {
    case feed = "每日线报"
    case perks = "我的提醒"
    case repayment = "还款与免息"

    var id: String { rawValue }
}

struct RepaymentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query private var allCards: [BankCard]
    @Query private var allRecords: [SpendingRecord]
    @Query(sort: [SortDescriptor(\CardReminder.createdAt, order: .reverse)])
    private var allReminders: [CardReminder]

    @AppStorage(PerkFeedService.preferredCitiesKey) private var preferredCitiesText = ""

    @State private var mode: ReminderTabMode = .feed
    @State private var showingNewReminder = false
    @State private var showingFeedSettings = false
    @State private var editingReminder: CardReminder?

    @State private var feedItems: [RemotePerkItem] = []
    @State private var isSyncingFeed = false
    @State private var feedStatusText: String?
    @State private var selectedChannelFilter: PerkChannel? = nil
    @State private var onlyMyBanks = false
    @State private var onlyMyCities = false

    private var activeCreditCards: [BankCard] {
        allCards.filter { !$0.isArchived && $0.cardType == .credit }
    }

    private var recommendedPerks: [RecommendedPerk] {
        PerkRecommendationEngine.recommendedTemplates(for: allCards)
    }

    private var addedTemplateIds: Set<String> {
        Set(allReminders.compactMap(\.templateId))
    }

    private var currentMonthInterval: DateInterval {
        let comps = Calendar.current.dateComponents([.year, .month], from: Date())
        return SpendingStatsEngine.monthInterval(year: comps.year ?? 2026, month: comps.month ?? 1)
    }

    private var interestFreeRanking: [(card: BankCard, days: Int)] {
        activeCreditCards.compactMap { card in
            guard let bDay = card.billingDay else { return nil }
            let days = CreditCardCycleEngine.interestFreeDays(
                billingDay: bDay,
                dueDay: card.dueDay,
                dueDaysAfterBilling: card.dueDaysAfterBilling
            )
            return days > 0 ? (card, days) : nil
        }.sorted { $0.days > $1.days }
    }

    private var upcomingBillings: [(card: BankCard, billingDate: Date, daysLeft: Int)] {
        activeCreditCards.compactMap { card in
            guard let bDay = card.billingDay else { return nil }
            let billingDate = CreditCardCycleEngine.nextBillingDate(billingDay: bDay)
            let daysLeft = CreditCardCycleEngine.daysUntilNextBilling(billingDay: bDay)
            return (card, billingDate, daysLeft)
        }.sorted {
            if $0.daysLeft != $1.daysLeft { return $0.daysLeft < $1.daysLeft }
            return $0.card.displayTitle < $1.card.displayTitle
        }
    }

    private var upcomingDues: [(card: BankCard, dueDate: Date, daysLeft: Int)] {
        activeCreditCards.compactMap { card in
            guard let bDay = card.billingDay,
                  let due = CreditCardCycleEngine.nextDueDate(
                    billingDay: bDay,
                    dueDay: card.dueDay,
                    dueDaysAfterBilling: card.dueDaysAfterBilling
                  ),
                  let left = CreditCardCycleEngine.daysUntilNextDue(
                    billingDay: bDay,
                    dueDay: card.dueDay,
                    dueDaysAfterBilling: card.dueDaysAfterBilling
                  ) else { return nil }
            return (card, due, left)
        }.sorted { $0.daysLeft < $1.daysLeft }
    }

    private var annualFeeCards: [(card: BankCard, completed: Int, target: Int)] {
        activeCreditCards.compactMap { card in
            guard let target = card.annualFeeTargetSwipes, target > 0 else { return nil }
            let prog = CreditCardCycleEngine.annualFeeSwipeProgress(
                records: card.records,
                cycleStartMonth: card.annualFeeCycleStartMonth,
                targetSwipes: target
            )
            return (card, prog.completed, prog.target)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: $mode) {
                    ForEach(ReminderTabMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                switch mode {
                case .feed:
                    dailyFeedList
                case .perks:
                    perksAndRemindersList
                case .repayment:
                    repaymentAndInterestFreeList
                }
            }
            .navigationTitle(mode.rawValue)
            .toolbar {
                if mode == .feed {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            Task { await syncRemoteFeed() }
                        } label: {
                            if isSyncingFeed {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .disabled(isSyncingFeed)

                        Button {
                            showingFeedSettings = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                    }
                } else if mode == .perks {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingNewReminder = true
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .onAppear {
                if feedItems.isEmpty {
                    feedItems = PerkFeedService.shared.loadCachedItems()
                }
            }
            .sheet(isPresented: $showingFeedSettings) {
                PerkFeedSettingsSheet {
                    Task { await syncRemoteFeed() }
                }
            }
            .sheet(isPresented: $showingNewReminder) {
                ReminderFormSheet()
            }
            .sheet(item: $editingReminder) { item in
                ReminderFormSheet(editingReminder: item)
            }
        }
    }

    private var filteredFeedItems: [RemotePerkItem] {
        PerkFeedService.filterItems(
            feedItems,
            cards: allCards,
            preferredCities: PerkFeedService.parseCitiesList(preferredCitiesText),
            channelFilter: selectedChannelFilter,
            onlyMyBanks: onlyMyBanks,
            onlyMyCities: onlyMyCities
        )
    }

    private var dailyFeedList: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        feedFilterChip(title: "全部", isSelected: selectedChannelFilter == nil && !onlyMyBanks && !onlyMyCities) {
                            selectedChannelFilter = nil
                            onlyMyBanks = false
                            onlyMyCities = false
                        }
                        feedFilterChip(title: "我的银行", isSelected: onlyMyBanks) {
                            onlyMyBanks.toggle()
                        }
                        feedFilterChip(title: "支付宝", isSelected: selectedChannelFilter == .alipay) {
                            selectedChannelFilter = (selectedChannelFilter == .alipay) ? nil : .alipay
                        }
                        feedFilterChip(title: "云闪付", isSelected: selectedChannelFilter == .unionpay) {
                            selectedChannelFilter = (selectedChannelFilter == .unionpay) ? nil : .unionpay
                        }
                        feedFilterChip(title: "银行立减", isSelected: selectedChannelFilter == .bank) {
                            selectedChannelFilter = (selectedChannelFilter == .bank) ? nil : .bank
                        }
                        feedFilterChip(title: "城市专区", isSelected: selectedChannelFilter == .city) {
                            selectedChannelFilter = (selectedChannelFilter == .city) ? nil : .city
                        }
                        if !PerkFeedService.parseCitiesList(preferredCitiesText).isEmpty {
                            feedFilterChip(title: "我的城市", isSelected: onlyMyCities) {
                                onlyMyCities.toggle()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                HStack {
                    if let last = PerkFeedService.shared.lastSyncDate {
                        Text("上次更新：\(last.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("点击右上角刷新按钮拉取今日羊毛线报")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let feedStatusText {
                        Text(feedStatusText)
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }

            Section("今日精选 & 订阅线报（\(filteredFeedItems.count)）") {
                if filteredFeedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(feedItems.isEmpty ? "暂无缓存线报，点击下方按钮立即拉取支付宝 / 云闪付 / 银行与城市专区活动。" : "当前筛选条件下暂无线报，可切换上方标签查看全部。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button {
                            Task { await syncRemoteFeed() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.subheadline.weight(.semibold))
                                Text("立即拉取最新羊毛")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSyncingFeed)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(filteredFeedItems) { item in
                        let isAdded = addedTemplateIds.contains(item.id)
                        NavigationLink {
                            PerkFeedDetailView(item: item, isAdded: isAdded) {
                                await addRemotePerkAsReminder(item)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .top, spacing: 8) {
                                    Text(item.title)
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Spacer(minLength: 4)
                                    Button {
                                        Task { await addRemotePerkAsReminder(item) }
                                    } label: {
                                        Text(isAdded ? "已提醒" : "+ 提醒")
                                            .font(.caption2.bold())
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(isAdded ? .secondary : .accentColor)
                                    .disabled(isAdded)
                                }

                                HStack(spacing: 6) {
                                    ForEach(item.parsedChannels.prefix(3)) { ch in
                                        Text(ch.displayName)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(channelColor(ch).opacity(0.14), in: Capsule())
                                            .foregroundStyle(channelColor(ch))
                                    }
                                    ForEach(item.bankNames.prefix(2), id: \.self) { bank in
                                        Text(bank)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.secondary.opacity(0.12), in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                    ForEach(item.cities.prefix(2), id: \.self) { city in
                                        Text(city)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                            .foregroundStyle(.orange)
                                    }
                                }

                                if !item.summary.isEmpty && item.summary != item.title {
                                    Text(item.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }

                                HStack {
                                    Text(item.sourceName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if let pub = item.publishedAt {
                                        Text("· \(pub.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("查看详情")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .refreshable {
            await syncRemoteFeed()
        }
    }

    private func feedFilterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func channelColor(_ ch: PerkChannel) -> Color {
        switch ch {
        case .alipay: return .blue
        case .unionpay: return .red
        case .bank: return .green
        case .city: return .orange
        case .other: return .secondary
        }
    }

    @MainActor
    private func syncRemoteFeed() async {
        isSyncingFeed = true
        defer { isSyncingFeed = false }
        let result = await PerkFeedService.shared.syncAllEnabledSources(cards: allCards, notifyNewMatches: false)
        feedItems = PerkFeedService.shared.loadCachedItems()
        if result.succeededSources > 0 {
            feedStatusText = "已更新 \(result.totalItems) 条"
        } else {
            feedStatusText = "当前离线 · 已展示精选"
        }
    }

    @MainActor
    private func addRemotePerkAsReminder(_ item: RemotePerkItem) async {
        _ = await RepaymentNotificationService.requestAuthorization()
        let matchedCard = allCards.first { card in
            !card.isArchived && item.bankNames.contains { b in
                card.bankName.contains(b) || b.contains(card.bankName)
            }
        }
        let newItem = CardReminder(
            title: item.title,
            detail: item.summary,
            bankName: matchedCard?.bankName ?? item.bankNames.first ?? "",
            cardId: matchedCard?.id,
            scheduleType: item.resolvedScheduleType,
            weekday: item.weekday ?? 6,
            dayOfMonth: item.dayOfMonth ?? 1,
            onceDate: item.resolvedScheduleType == .once ? Date() : nil,
            hour: item.hour ?? 9,
            minute: item.minute ?? 58,
            isEnabled: true,
            templateId: item.id
        )
        modelContext.insert(newItem)
        try? modelContext.save()
        let latest = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
        await RepaymentNotificationService.reschedulePerkReminders(latest)
    }

    private var perksAndRemindersList: some View {
        List {
            Section {
                if allReminders.isEmpty {
                    Text("还没有添加提醒。点下方为你持有的卡片推荐的羊毛一键加入，或点右上角 + 新建自定义周期提醒。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(allReminders) { item in
                        reminderRow(item)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            modelContext.delete(allReminders[idx])
                        }
                        try? modelContext.save()
                        let latest = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? []
                        Task { await RepaymentNotificationService.reschedulePerkReminders(latest) }
                    }
                }
            } header: {
                Text("我的提醒与权益打卡（\(allReminders.count)）")
            }

            Section {
                if recommendedPerks.isEmpty {
                    Text("在「卡册」中添加银行卡后，这里会自动根据你持有的银行与卡组织推荐对应的常驻羊毛模板。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recommendedPerks) { rec in
                        let isAdded = addedTemplateIds.contains(rec.id)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(rec.template.title)
                                        .font(.subheadline.bold())
                                    Text(rec.matchReason)
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }
                                Spacer()
                                Button {
                                    Task { await addRecommendedPerk(rec) }
                                } label: {
                                    Text(isAdded ? "已加入" : "+ 加入提醒")
                                        .font(.caption.bold())
                                }
                                .buttonStyle(.bordered)
                                .tint(isAdded ? .secondary : .accentColor)
                                .disabled(isAdded)
                            }
                            Text(rec.template.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("为你持有的卡片智能推荐（\(recommendedPerks.count)）")
            } footer: {
                Text("仅根据你卡册中未归档的银行与卡组织本地匹配，零联网、保护隐私。")
            }
        }
    }

    @ViewBuilder
    private func reminderRow(_ item: CardReminder) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Button {
                    editingReminder = item
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.subheadline.bold())
                                .foregroundStyle(.primary)
                            if !item.bankName.isEmpty {
                                Text(item.bankName)
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(item.scheduleDescription)
                            .font(.caption)
                            .foregroundStyle(item.isEnabled ? Color.accentColor : .secondary)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { newValue in
                        item.isEnabled = newValue
                        try? modelContext.save()
                        Task {
                            if newValue {
                                _ = await RepaymentNotificationService.requestAuthorization()
                            }
                            let latest = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
                            await RepaymentNotificationService.reschedulePerkReminders(latest)
                        }
                    }
                ))
                .labelsHidden()
            }

            if !item.detail.isEmpty {
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if item.targetCount > 0 {
                HStack {
                    Text("权益打卡：\(item.completedCount) / \(item.targetCount) 次")
                        .font(.caption.bold())
                        .foregroundStyle(item.completedCount >= item.targetCount ? .green : .primary)
                    Spacer()
                    Button {
                        if item.completedCount > 0 {
                            item.completedCount -= 1
                            try? modelContext.save()
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)

                    Button {
                        if item.completedCount < item.targetCount {
                            item.completedCount += 1
                            try? modelContext.save()
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }
                ProgressView(value: Double(min(item.completedCount, item.targetCount)), total: Double(item.targetCount))
                    .tint(item.completedCount >= item.targetCount ? .green : .accentColor)
            }

            if let targetSpend = item.spendingTargetAmount, targetSpend > 0 {
                let currentSpend = monthlySpendForReminder(item)
                let progress = min(
                    NSDecimalNumber(decimal: currentSpend).doubleValue,
                    NSDecimalNumber(decimal: targetSpend).doubleValue
                )
                let totalDouble = NSDecimalNumber(decimal: targetSpend).doubleValue
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("本月消费达标")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(CurrencyFormatter.rmb(currentSpend)) / \(CurrencyFormatter.rmb(targetSpend))")
                            .font(.caption.monospacedDigit().bold())
                            .foregroundStyle(currentSpend >= targetSpend ? .green : .primary)
                    }
                    ProgressView(value: max(0, progress), total: max(1, totalDouble))
                        .tint(currentSpend >= targetSpend ? .green : .orange)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func monthlySpendForReminder(_ item: CardReminder) -> Decimal {
        let interval = currentMonthInterval
        let matched = allRecords.filter { rec in
            guard rec.date >= interval.start && rec.date < interval.end else { return false }
            if let cardId = item.cardId {
                return rec.card?.id == cardId
            }
            if !item.bankName.isEmpty {
                return rec.card?.bankName == item.bankName
            }
            return true
        }
        return SpendingStatsEngine.cycleTotals(records: matched, in: interval).netSpend
    }

    @MainActor
    private func addRecommendedPerk(_ rec: RecommendedPerk) async {
        _ = await RepaymentNotificationService.requestAuthorization()
        let t = rec.template
        let newItem = CardReminder(
            title: t.title,
            detail: t.detail,
            bankName: rec.suggestedBankName.isEmpty ? t.bankTag : rec.suggestedBankName,
            cardId: rec.suggestedCardId,
            scheduleType: t.scheduleType,
            weekday: t.weekday,
            dayOfMonth: t.dayOfMonth,
            monthOfYear: t.monthOfYear,
            hour: t.hour,
            minute: t.minute,
            isEnabled: true,
            targetCount: t.defaultTargetCount,
            completedCount: 0,
            spendingTargetAmount: t.defaultSpendingTarget,
            templateId: t.id
        )
        modelContext.insert(newItem)
        try? modelContext.save()
        let latest = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
        await RepaymentNotificationService.reschedulePerkReminders(latest)
    }

    private var repaymentAndInterestFreeList: some View {
        List {
            if activeCreditCards.isEmpty {
                ContentUnavailableView(
                    "暂无信用卡",
                    systemImage: "calendar.badge.clock",
                    description: Text("添加信用卡并填写账单日与还款日后，这里会自动计算今日最长免息期、还款倒计时和年费刷免进度。")
                )
            } else {
                Section("今日刷哪张最划算（免息期排行）") {
                    if interestFreeRanking.isEmpty {
                        Text("请为信用卡设置账单日与还款日以计算免息期。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(interestFreeRanking.enumerated()), id: \.element.card.id) { index, item in
                            NavigationLink {
                                CardDetailView(card: item.card)
                            } label: {
                                HStack {
                                    Text("\(index + 1)")
                                        .font(.caption.bold())
                                        .frame(width: 24, height: 24)
                                        .background(index == 0 ? Color.green.opacity(0.2) : Color.secondary.opacity(0.15), in: Circle())
                                        .foregroundStyle(index == 0 ? .green : .secondary)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.card.displayTitle).font(.subheadline.bold())
                                        Text("尾号 \(item.card.lastFourDigits) · 每月 \(item.card.billingDay ?? 1) 日出账")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Text("\(item.days) 天")
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(index == 0 ? .green : .primary)
                                }
                            }
                        }
                    }
                }

                Section("近期账单日到期排行") {
                    if upcomingBillings.isEmpty {
                        Text("暂未配置账单日。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(upcomingBillings, id: \.card.id) { item in
                            NavigationLink {
                                CardDetailView(card: item.card)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.card.displayTitle).font(.subheadline.bold())
                                        Text("尾号 \(item.card.lastFourDigits) · 账单日：\(item.billingDate.formatted(date: .abbreviated, time: .omitted))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(item.daysLeft == 0 ? "今天出账" : "\(item.daysLeft) 天后")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            (item.daysLeft <= 3 ? Color.orange : Color.teal).opacity(0.15),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(item.daysLeft <= 3 ? .orange : .teal)
                                }
                            }
                        }
                    }
                }

                Section("近期还款倒计时") {
                    if upcomingDues.isEmpty {
                        Text("暂未配置还款日。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(upcomingDues, id: \.card.id) { item in
                            NavigationLink {
                                CardDetailView(card: item.card)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.card.displayTitle).font(.subheadline.bold())
                                        Text("还款日：\(item.dueDate.formatted(date: .abbreviated, time: .omitted))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(item.daysLeft == 0 ? "今天到期" : "\(item.daysLeft) 天后")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            (item.daysLeft <= 3 ? Color.red : Color.blue).opacity(0.15),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(item.daysLeft <= 3 ? .red : .blue)
                                }
                            }
                        }
                    }
                }

                if !annualFeeCards.isEmpty {
                    Section("免年费刷卡进度") {
                        ForEach(annualFeeCards, id: \.card.id) { item in
                            NavigationLink {
                                CardDetailView(card: item.card)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(item.card.displayTitle).font(.subheadline.bold())
                                        Spacer()
                                        Text("\(item.completed) / \(item.target) 笔")
                                            .font(.caption.bold())
                                            .foregroundStyle(item.completed >= item.target ? .green : .secondary)
                                    }
                                    ProgressView(
                                        value: Double(min(item.completed, item.target)),
                                        total: Double(item.target)
                                    )
                                    .tint(item.completed >= item.target ? .green : .accentColor)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
        }
    }
}
