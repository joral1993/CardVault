import SwiftData
import SwiftUI

struct ReminderFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\BankCard.sortOrder), SortDescriptor(\BankCard.createdAt, order: .reverse)])
    private var allCards: [BankCard]
    @Query private var allReminders: [CardReminder]

    let editingReminder: CardReminder?

    @State private var title = ""
    @State private var detail = ""
    @State private var bankName = ""
    @State private var selectedCardId: UUID?
    @State private var scheduleType: ReminderScheduleType = .monthly
    @State private var weekday = 6
    @State private var dayOfMonth = 1
    @State private var monthOfYear = 1
    @State private var onceDate = Date()
    @State private var reminderTime: Date = Calendar.current.date(bySettingHour: 9, minute: 58, second: 0, of: Date()) ?? Date()
    @State private var isEnabled = true
    @State private var targetCount = 0
    @State private var completedCount = 0
    @State private var spendingTargetText = ""

    init(editingReminder: CardReminder? = nil) {
        self.editingReminder = editingReminder
    }

    private var activeCards: [BankCard] {
        allCards.filter { !$0.isArchived }
    }

    private let weekdayOptions: [(Int, String)] = [
        (2, "周一"), (3, "周二"), (4, "周三"), (5, "周四"), (6, "周五"), (7, "周六"), (1, "周日")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("活动 / 权益信息") {
                    TextField("标题（如：交行最红星期五抢券）", text: $title)
                    TextField("说明 / 参与路径备注（可选）", text: $detail, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("关联银行（可选，如：农业银行）", text: $bankName)

                    Picker("绑定具体卡片（可选）", selection: $selectedCardId) {
                        Text("不绑定单卡（按银行统计）").tag(Optional<UUID>.none)
                        ForEach(activeCards) { card in
                            Text("\(card.displayTitle) (\(card.lastFourDigits))").tag(Optional(card.id))
                        }
                    }
                    .onChange(of: selectedCardId) { _, newId in
                        if let newId, let card = activeCards.first(where: { $0.id == newId }) {
                            bankName = card.bankName
                        }
                    }
                }

                Section("提醒周期与时间") {
                    Toggle("开启本地通知推送", isOn: $isEnabled)

                    Picker("频率", selection: $scheduleType) {
                        ForEach(ReminderScheduleType.allCases) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch scheduleType {
                    case .weekly:
                        Picker("每周", selection: $weekday) {
                            ForEach(weekdayOptions, id: \.0) { item in
                                Text(item.1).tag(item.0)
                            }
                        }
                    case .monthly:
                        Picker("每月", selection: $dayOfMonth) {
                            ForEach(1...28, id: \.self) { d in
                                Text("\(d) 日").tag(d)
                            }
                        }
                    case .yearly:
                        Picker("月份", selection: $monthOfYear) {
                            ForEach(1...12, id: \.self) { m in
                                Text("\(m) 月").tag(m)
                            }
                        }
                        Picker("日期", selection: $dayOfMonth) {
                            ForEach(1...28, id: \.self) { d in
                                Text("\(d) 日").tag(d)
                            }
                        }
                    case .once:
                        DatePicker("提醒日期", selection: $onceDate, displayedComponents: .date)
                    }

                    DatePicker("提醒时间", selection: $reminderTime, displayedComponents: .hourAndMinute)
                }

                Section("权益打卡与消费达标（可选）") {
                    Stepper("权益目标次数：\(targetCount == 0 ? "不启用计数" : "\(targetCount) 次")", value: $targetCount, in: 0...50)
                    if targetCount > 0 {
                        Stepper("当前已用 / 已领：\(completedCount) 次", value: $completedCount, in: 0...targetCount)
                    }
                    TextField("本月消费达标金额（元，如 5000）", text: $spendingTargetText)
                        .keyboardType(.decimalPad)
                }
            }
            .navigationTitle(editingReminder == nil ? "新建提醒 / 羊毛" : "编辑提醒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task { await saveReminder() }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { populateIfEditing() }
        }
    }

    private func populateIfEditing() {
        guard let item = editingReminder else { return }
        title = item.title
        detail = item.detail
        bankName = item.bankName
        selectedCardId = item.cardId
        scheduleType = item.scheduleType
        weekday = item.weekday
        dayOfMonth = item.dayOfMonth
        monthOfYear = item.monthOfYear
        onceDate = item.onceDate ?? Date()
        reminderTime = Calendar.current.date(bySettingHour: item.hour, minute: item.minute, second: 0, of: Date()) ?? Date()
        isEnabled = item.isEnabled
        targetCount = item.targetCount
        completedCount = item.completedCount
        spendingTargetText = item.spendingTargetAmount.map { "\($0)" } ?? ""
    }

    @MainActor
    private func saveReminder() async {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        if isEnabled {
            _ = await RepaymentNotificationService.requestAuthorization()
        }

        let timeComps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let h = timeComps.hour ?? 9
        let m = timeComps.minute ?? 58
        let targetAmount = Decimal(string: spendingTargetText.trimmingCharacters(in: .whitespacesAndNewlines))

        if let item = editingReminder {
            item.title = trimmedTitle
            item.detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            item.bankName = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
            item.cardId = selectedCardId
            item.scheduleType = scheduleType
            item.weekday = weekday
            item.dayOfMonth = dayOfMonth
            item.monthOfYear = monthOfYear
            item.onceDate = (scheduleType == .once) ? onceDate : nil
            item.hour = h
            item.minute = m
            item.isEnabled = isEnabled
            item.targetCount = targetCount
            item.completedCount = min(completedCount, targetCount)
            item.spendingTargetAmount = targetAmount
        } else {
            let newItem = CardReminder(
                title: trimmedTitle,
                detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                bankName: bankName.trimmingCharacters(in: .whitespacesAndNewlines),
                cardId: selectedCardId,
                scheduleType: scheduleType,
                weekday: weekday,
                dayOfMonth: dayOfMonth,
                monthOfYear: monthOfYear,
                onceDate: (scheduleType == .once) ? onceDate : nil,
                hour: h,
                minute: m,
                isEnabled: isEnabled,
                targetCount: targetCount,
                completedCount: min(completedCount, targetCount),
                spendingTargetAmount: targetAmount
            )
            modelContext.insert(newItem)
        }

        try? modelContext.save()
        let latest = (try? modelContext.fetch(FetchDescriptor<CardReminder>())) ?? allReminders
        await RepaymentNotificationService.reschedulePerkReminders(latest)
        dismiss()
    }
}
