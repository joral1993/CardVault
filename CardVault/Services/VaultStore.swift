import Combine
import Foundation

private struct PersistedVaultSnapshot: Codable {
    let version: Int
    let cards: [PersistedCard]
    let records: [PersistedRecord]
    let reminders: [PersistedReminder]
}

private struct PersistedCard: Codable {
    let id: UUID
    let bankName: String
    let cardName: String
    let cardTypeRaw: String
    let networkRaw: String
    let lastFourDigits: String
    let expiryDisplay: String?
    let openingBranch: String
    let creditLimit: Decimal?
    let temporaryLimit: Decimal?
    let temporaryLimitExpiry: Date?
    let billingDay: Int?
    let dueDay: Int?
    let dueDaysAfterBilling: Int?
    let annualFeeAmount: Decimal?
    let annualFeeTargetSwipes: Int?
    let annualFeeCycleStartMonth: Int
    let themePresetId: String
    let customImageFilename: String?
    let customImageIsVertical: Bool?
    let displayVerticalAsHorizontal: Bool?
    let sortOrder: Int
    let isArchived: Bool
    let notes: String
    let createdAt: Date
}

private struct PersistedRecord: Codable {
    let id: UUID
    let cardId: UUID?
    let amountCents: Int64
    let date: Date
    let merchant: String
    let categoryRaw: String
    let entrySourceRaw: String
    let transactionTypeRaw: String?
    let sortOrder: Int?
    let swipeCount: Int
    let isRefund: Bool
    let notes: String
    let createdAt: Date
}

private struct PersistedReminder: Codable {
    let id: UUID
    let title: String
    let detail: String
    let bankName: String
    let cardId: UUID?
    let scheduleTypeRaw: String
    let weekday: Int
    let dayOfMonth: Int
    let monthOfYear: Int
    let onceDate: Date?
    let hour: Int
    let minute: Int
    let isEnabled: Bool
    let targetCount: Int
    let completedCount: Int
    let spendingTargetCents: Int64?
    let templateId: String?
    let createdAt: Date
}

@MainActor
final class VaultStore: ObservableObject {
    @Published var cards: [BankCard] = []
    @Published var records: [SpendingRecord] = []
    @Published var reminders: [CardReminder] = []

    private let storageURL: URL?

    init(storageURL: URL? = VaultStore.defaultStorageURL()) {
        self.storageURL = storageURL
        load()
    }

    static func inMemory() -> VaultStore {
        VaultStore(storageURL: nil)
    }

    nonisolated static func defaultStorageURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("cardvault_store.json")
    }

    func addCard(_ card: BankCard) {
        if !cards.contains(where: { $0.id == card.id }) {
            cards.append(card)
        }
        save()
    }

    func deleteCard(_ card: BankCard) {
        let cardRecordIds = Set(card.records.map(\.id))
        records.removeAll { $0.card?.id == card.id || cardRecordIds.contains($0.id) }
        card.records.removeAll()
        cards.removeAll { $0.id == card.id }
        save()
    }

    func addRecord(_ record: SpendingRecord, to card: BankCard) {
        record.card = card
        if !card.records.contains(where: { $0.id == record.id }) {
            card.records.append(record)
        }
        if !records.contains(where: { $0.id == record.id }) {
            records.append(record)
        }
        save()
    }

    func deleteRecord(_ record: SpendingRecord) {
        if let card = record.card {
            card.records.removeAll { $0.id == record.id }
        }
        for card in cards {
            card.records.removeAll { $0.id == record.id }
        }
        records.removeAll { $0.id == record.id }
        save()
    }

    func addReminder(_ reminder: CardReminder) {
        if !reminders.contains(where: { $0.id == reminder.id }) {
            reminders.append(reminder)
        }
        save()
    }

    func deleteReminder(_ reminder: CardReminder) {
        reminders.removeAll { $0.id == reminder.id }
        save()
    }

    func clearAllCardsAndRecords() {
        for card in cards {
            card.records.removeAll()
        }
        cards.removeAll()
        records.removeAll()
        save()
    }

    func save() {
        objectWillChange.send()
        persist()
    }

    private func load() {
        guard let url = storageURL,
              let data = try? Data(contentsOf: url) else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(PersistedVaultSnapshot.self, from: data) else {
            return
        }

        var loadedCards: [BankCard] = []
        var cardMap: [UUID: BankCard] = [:]
        for item in snapshot.cards {
            let card = BankCard(
                id: item.id,
                bankName: item.bankName,
                cardName: item.cardName,
                cardType: CardType(rawValue: item.cardTypeRaw) ?? .credit,
                network: CardNetwork(rawValue: item.networkRaw) ?? .unionPay,
                lastFourDigits: item.lastFourDigits,
                expiryDisplay: item.expiryDisplay,
                openingBranch: item.openingBranch,
                creditLimit: item.creditLimit,
                temporaryLimit: item.temporaryLimit,
                temporaryLimitExpiry: item.temporaryLimitExpiry,
                billingDay: item.billingDay,
                dueDay: item.dueDay,
                dueDaysAfterBilling: item.dueDaysAfterBilling,
                annualFeeAmount: item.annualFeeAmount,
                annualFeeTargetSwipes: item.annualFeeTargetSwipes,
                annualFeeCycleStartMonth: item.annualFeeCycleStartMonth,
                themePresetId: item.themePresetId,
                customImageFilename: item.customImageFilename,
                customImageIsVertical: item.customImageIsVertical ?? false,
                displayVerticalAsHorizontal: item.displayVerticalAsHorizontal ?? false,
                sortOrder: item.sortOrder,
                isArchived: item.isArchived,
                notes: item.notes,
                createdAt: item.createdAt
            )
            loadedCards.append(card)
            cardMap[card.id] = card
        }

        var loadedRecords: [SpendingRecord] = []
        for item in snapshot.records {
            let parentCard = item.cardId.flatMap { cardMap[$0] }
            let rec = SpendingRecord(
                id: item.id,
                card: parentCard,
                amount: Decimal(item.amountCents) / 100,
                date: item.date,
                merchant: item.merchant,
                category: SpendingCategory(rawValue: item.categoryRaw) ?? .other,
                entrySource: EntrySource(rawValue: item.entrySourceRaw) ?? .manual,
                transactionType: item.transactionTypeRaw.flatMap(TransactionType.init(rawValue:)),
                sortOrder: item.sortOrder,
                swipeCount: item.swipeCount,
                isRefund: item.isRefund,
                notes: item.notes,
                createdAt: item.createdAt
            )
            parentCard?.records.append(rec)
            loadedRecords.append(rec)
        }

        let loadedReminders: [CardReminder] = snapshot.reminders.map { item in
            CardReminder(
                id: item.id,
                title: item.title,
                detail: item.detail,
                bankName: item.bankName,
                cardId: item.cardId,
                scheduleType: ReminderScheduleType(rawValue: item.scheduleTypeRaw) ?? .monthly,
                weekday: item.weekday,
                dayOfMonth: item.dayOfMonth,
                monthOfYear: item.monthOfYear,
                onceDate: item.onceDate,
                hour: item.hour,
                minute: item.minute,
                isEnabled: item.isEnabled,
                targetCount: item.targetCount,
                completedCount: item.completedCount,
                spendingTargetAmount: item.spendingTargetCents.map { Decimal($0) / 100 },
                templateId: item.templateId,
                createdAt: item.createdAt
            )
        }

        self.cards = loadedCards
        self.records = loadedRecords
        self.reminders = loadedReminders
    }

    private func persist() {
        guard let url = storageURL else { return }
        let snapshot = PersistedVaultSnapshot(
            version: 1,
            cards: cards.map { card in
                PersistedCard(
                    id: card.id,
                    bankName: card.bankName,
                    cardName: card.cardName,
                    cardTypeRaw: card.cardTypeRaw,
                    networkRaw: card.networkRaw,
                    lastFourDigits: card.lastFourDigits,
                    expiryDisplay: card.expiryDisplay,
                    openingBranch: card.openingBranch,
                    creditLimit: card.creditLimit,
                    temporaryLimit: card.temporaryLimit,
                    temporaryLimitExpiry: card.temporaryLimitExpiry,
                    billingDay: card.billingDay,
                    dueDay: card.dueDay,
                    dueDaysAfterBilling: card.dueDaysAfterBilling,
                    annualFeeAmount: card.annualFeeAmount,
                    annualFeeTargetSwipes: card.annualFeeTargetSwipes,
                    annualFeeCycleStartMonth: card.annualFeeCycleStartMonth,
                    themePresetId: card.themePresetId,
                    customImageFilename: card.customImageFilename,
                    customImageIsVertical: card.customImageIsVertical,
                    displayVerticalAsHorizontal: card.displayVerticalAsHorizontal,
                    sortOrder: card.sortOrder,
                    isArchived: card.isArchived,
                    notes: card.notes,
                    createdAt: card.createdAt
                )
            },
            records: records.map { rec in
                PersistedRecord(
                    id: rec.id,
                    cardId: rec.card?.id,
                    amountCents: rec.amountCents,
                    date: rec.date,
                    merchant: rec.merchant,
                    categoryRaw: rec.categoryRaw,
                    entrySourceRaw: rec.entrySourceRaw,
                    transactionTypeRaw: rec.transactionTypeRaw,
                    sortOrder: rec.sortOrder,
                    swipeCount: rec.swipeCount,
                    isRefund: rec.isRefund,
                    notes: rec.notes,
                    createdAt: rec.createdAt
                )
            },
            reminders: reminders.map { rem in
                PersistedReminder(
                    id: rem.id,
                    title: rem.title,
                    detail: rem.detail,
                    bankName: rem.bankName,
                    cardId: rem.cardId,
                    scheduleTypeRaw: rem.scheduleTypeRaw,
                    weekday: rem.weekday,
                    dayOfMonth: rem.dayOfMonth,
                    monthOfYear: rem.monthOfYear,
                    onceDate: rem.onceDate,
                    hour: rem.hour,
                    minute: rem.minute,
                    isEnabled: rem.isEnabled,
                    targetCount: rem.targetCount,
                    completedCount: rem.completedCount,
                    spendingTargetCents: rem.spendingTargetCents,
                    templateId: rem.templateId,
                    createdAt: rem.createdAt
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
