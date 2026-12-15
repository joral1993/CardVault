import Foundation

struct PerkTemplate: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let bankTag: String
    let matchBankNames: [String]
    let matchNetworks: [CardNetwork]
    let matchCardTypes: [CardType]
    let matchCardNameKeywords: [String]
    let scheduleType: ReminderScheduleType
    let weekday: Int
    let dayOfMonth: Int
    let monthOfYear: Int
    let hour: Int
    let minute: Int
    let defaultTargetCount: Int
    let defaultSpendingTarget: Decimal?
}

struct RecommendedPerk: Identifiable {
    let id: String
    let template: PerkTemplate
    let matchReason: String
    let suggestedCardId: UUID?
    let suggestedBankName: String
}

struct PerkRecommendationEngine {
    static let catalog: [PerkTemplate] = [
        // 农业银行
        PerkTemplate(
            id: "abc_daily_cashback",
            title: "农行天天返现 / 微信支付宝领返现",
            detail: "农行掌银信用卡频道报名并领取当月消费返现与浓情相伴权益。",
            bankTag: "农业银行",
            matchBankNames: ["农业银行", "农行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 6, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 1, defaultSpendingTarget: 5000
        ),
        PerkTemplate(
            id: "abc_5x_points",
            title: "农行 5 倍积分包 / 月度会员抢购",
            detail: "月初检查 5 倍积分包续订与农行掌银月度立减金活动。",
            bankTag: "农业银行",
            matchBankNames: ["农业银行", "农行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        // 工商银行
        PerkTemplate(
            id: "icbc_daily_draw",
            title: "工行刷卡金天天抽 / 爱购消费券",
            detail: "工银 e 生活领取刷卡金、微信立减金及周末爱购活动券。",
            bankTag: "工商银行",
            matchBankNames: ["工商银行", "工行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 6, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 4, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "icbc_weekend",
            title: "工行爱购周末餐饮 / 商超满减",
            detail: "周六日上午抢工行爱购周末 5 折或满减券。",
            bankTag: "工商银行",
            matchBankNames: ["工商银行", "工行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 7, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 55,
            defaultTargetCount: 0, defaultSpendingTarget: nil
        ),
        // 建设银行
        PerkTemplate(
            id: "ccb_saturday",
            title: "建行龙卡星期六 / 建行生活领券",
            detail: "周六上午抢建行生活外卖券、商超满减及龙卡星期六立减。",
            bankTag: "建设银行",
            matchBankNames: ["建设银行", "建行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 7, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 55,
            defaultTargetCount: 0, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "ccb_dashanbai_perks",
            title: "建行高端卡权益打卡（接送机 / 酒店 / 贵宾厅）",
            detail: "定期核对年度接送机、星级酒店及 PP/龙腾贵宾厅剩余次数，避免年底过期。",
            bankTag: "建设银行",
            matchBankNames: ["建设银行", "建行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: ["大山白", "尊享白", "白金"],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 15, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 6, defaultSpendingTarget: nil
        ),
        // 招商银行
        PerkTemplate(
            id: "cmb_wednesday",
            title: "招行周三 5 折饭票 / 掌上生活抢券",
            detail: "每周三上午 10:00 掌上生活抢热门餐饮 5 折代金券。",
            bankTag: "招商银行",
            matchBankNames: ["招商银行", "招行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 4, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 0, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "cmb_classic_perks",
            title: "招行经典白年度权益（300 酒店 / 体检 / 洗牙 / 贵宾厅）",
            detail: "检查经典白年度 6 次机场贵宾厅、体检、洗牙及 300 精选酒店使用进度。",
            bankTag: "招商银行",
            matchBankNames: ["招商银行", "招行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: ["经典白", "百夫长", "钻石", "白金"],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 20, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 6, defaultSpendingTarget: nil
        ),
        // 交通银行
        PerkTemplate(
            id: "bocom_friday",
            title: "交行最红星期五（加油 / 超市 / 便利店）",
            detail: "每周五在买单吧领最红星期五秒减券并核对上月消费达标情况。",
            bankTag: "交通银行",
            matchBankNames: ["交通银行", "交行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 6, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 4, defaultSpendingTarget: 3000
        ),
        // 中国银行
        PerkTemplate(
            id: "boc_monthly_coupon",
            title: "中行月度微信立减金 / 跨境返现报名",
            detail: "月初在中行 App / 缤纷生活报名当月消费达标与境外返现活动。",
            bankTag: "中国银行",
            matchBankNames: ["中国银行", "中行"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 30,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        // 中信 / 广发 / 平安 / 兴业 / 浦发 / 邮储 / 光大
        PerkTemplate(
            id: "citic_9_points",
            title: "中信 9 分享兑 / 36+1 新生活权益",
            detail: "核对中信动卡空间月度消费达标权益并及时兑换。",
            bankTag: "中信银行",
            matchBankNames: ["中信银行", "中信"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 10, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "cgb_friday",
            title: "广发超级广发日（周五 5 折抢券）",
            detail: "每周五上午 10:00 发现精彩 App 抢星巴克/喜茶/商超 5 折券。",
            bankTag: "广发银行",
            matchBankNames: ["广发银行", "广发"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .weekly, weekday: 6, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 58,
            defaultTargetCount: 0, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "pab_refuel",
            title: "平安好车主加油返现 / 月度消费达标",
            detail: "核对平安口袋银行本月加油返现与消费达标进度。",
            bankTag: "平安银行",
            matchBankNames: ["平安银行", "平安"],
            matchNetworks: [],
            matchCardTypes: [.credit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 15, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: 2000
        ),
        // 储蓄卡通用
        PerkTemplate(
            id: "debit_monthly_coupon",
            title: "储蓄卡月月领微信/支付宝立减金",
            detail: "检查名下各行储蓄卡在云闪付及手机银行的月度签到/资产达标立减金。",
            bankTag: "储蓄卡",
            matchBankNames: [],
            matchNetworks: [],
            matchCardTypes: [.debit],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 1, monthOfYear: 1, hour: 9, minute: 30,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        // 卡组织常驻羊毛
        PerkTemplate(
            id: "unionpay_wujie",
            title: "云闪付银联无界卡 / 白金卡月度领券",
            detail: "云闪付 App 查收银联无界卡消费达标券及白金卡 1 元机场贵宾厅权益。",
            bankTag: "银联",
            matchBankNames: [],
            matchNetworks: [.unionPay],
            matchCardTypes: [],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 5, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "mastercard_challenge",
            title: "万事达消费大挑战 / 境外笔笔返现",
            detail: "检查万事达卡小程序当月消费大挑战进度、境外返现报名及酒店/携程匹配权益。",
            bankTag: "Mastercard",
            matchBankNames: [],
            matchNetworks: [.mastercard],
            matchCardTypes: [],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 2, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "visa_perks",
            title: "Visa 一元购 / 境外返现权益检查",
            detail: "在 Visa 官方服务号查看当月一元购咖啡、视频会员及境外返现名额。",
            bankTag: "Visa",
            matchBankNames: [],
            matchNetworks: [.visa],
            matchCardTypes: [],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 3, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        ),
        PerkTemplate(
            id: "amex_perks",
            title: "运通星级酒店餐饮 / 专属返现活动",
            detail: "检查美国运通小程序当月餐饮 7 折、酒店礼遇及消费返现活动。",
            bankTag: "Amex",
            matchBankNames: [],
            matchNetworks: [.amex],
            matchCardTypes: [],
            matchCardNameKeywords: [],
            scheduleType: .monthly, weekday: 2, dayOfMonth: 3, monthOfYear: 1, hour: 10, minute: 0,
            defaultTargetCount: 1, defaultSpendingTarget: nil
        )
    ]

    static func recommendedTemplates(for cards: [BankCard]) -> [RecommendedPerk] {
        let activeCards = cards.filter { !$0.isArchived }
        guard !activeCards.isEmpty else { return [] }

        var results: [RecommendedPerk] = []

        for template in catalog {
            let matchedCards = activeCards.filter { card in
                if !template.matchBankNames.isEmpty {
                    let bankMatch = template.matchBankNames.contains { kw in
                        card.bankName.contains(kw)
                    }
                    if !bankMatch { return false }
                }
                if !template.matchNetworks.isEmpty {
                    if !template.matchNetworks.contains(card.network) { return false }
                }
                if !template.matchCardTypes.isEmpty {
                    if !template.matchCardTypes.contains(card.cardType) { return false }
                }
                if !template.matchCardNameKeywords.isEmpty {
                    let fullTitle = "\(card.bankName) \(card.cardName) \(card.notes)"
                    let kwMatch = template.matchCardNameKeywords.contains { fullTitle.contains($0) }
                    if !kwMatch { return false }
                }
                return true
            }

            guard !matchedCards.isEmpty else { continue }

            let first = matchedCards[0]
            let reason: String
            if !template.matchBankNames.isEmpty {
                reason = "匹配：\(first.bankName)（\(matchedCards.count) 张）"
            } else if !template.matchNetworks.isEmpty {
                reason = "匹配：\(first.network.displayName) 卡（\(matchedCards.count) 张）"
            } else {
                reason = "匹配：\(first.cardType.displayName)（\(matchedCards.count) 张）"
            }

            results.append(
                RecommendedPerk(
                    id: template.id,
                    template: template,
                    matchReason: reason,
                    suggestedCardId: matchedCards.count == 1 ? first.id : nil,
                    suggestedBankName: template.matchBankNames.isEmpty ? "" : first.bankName
                )
            )
        }

        return results
    }
}
