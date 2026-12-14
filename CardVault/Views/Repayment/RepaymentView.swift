import SwiftData
import SwiftUI

struct RepaymentView: View {
    @Query private var allCards: [BankCard]

    private var activeCreditCards: [BankCard] {
        allCards.filter { !$0.isArchived && $0.cardType == .credit }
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
            .navigationTitle("还款与免息")
        }
    }
}
