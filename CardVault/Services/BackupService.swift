import CryptoKit
import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

enum RestoreMode {
    case merge
    case replaceAll
}

enum BackupError: Error, LocalizedError {
    case passphraseRequired
    case invalidFormat
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .passphraseRequired:
            return "导出含敏感信息的备份必须设置口令"
        case .invalidFormat:
            return "备份文件格式无效或已损坏"
        case .decryptionFailed:
            return "解密失败，请检查备份口令是否正确"
        }
    }
}

struct BackupEnvelope: Codable {
    let formatVersion: Int
    let isEncrypted: Bool
    let saltBase64: String?
    let payloadBase64: String
}

struct BackupPayload: Codable {
    let exportedAt: Date
    let includesSecrets: Bool
    let cards: [BackupCardDTO]
    let reminders: [BackupReminderDTO]?
}

struct BackupReminderDTO: Codable {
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

struct BackupCardDTO: Codable {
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
    let customImageBase64: String?
    let customImageIsVertical: Bool?
    let displayVerticalAsHorizontal: Bool?
    let sortOrder: Int
    let isArchived: Bool
    let notes: String
    let createdAt: Date
    let secret: CardSecretPayload?
    let records: [BackupRecordDTO]
}

struct BackupRecordDTO: Codable {
    let id: UUID
    let amount: Decimal
    let date: Date
    let merchant: String
    let categoryRaw: String
    let entrySourceRaw: String
    let transactionTypeRaw: String?
    let swipeCount: Int
    let isRefund: Bool
    let notes: String
    let createdAt: Date
}

struct RestoreSummary {
    let cardsImported: Int
    let recordsImported: Int
    let remindersImported: Int
}

final class BackupService {
    private static let kdfIterations = 30_000

    static func exportBackup(
        cards: [BankCard],
        reminders: [CardReminder] = [],
        includeSecrets: Bool,
        passphrase: String?,
        secretStore: SecretStoring = KeychainSecretStore.shared,
        faceStorage: CardFaceStorage = CardFaceStorage.shared
    ) throws -> Data {
        if includeSecrets {
            let trimmed = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else {
                throw BackupError.passphraseRequired
            }
        }

        let cardDTOs: [BackupCardDTO] = cards.map { card in
            let secret = includeSecrets ? secretStore.load(for: card.id) : nil
            let imgData = faceStorage.loadImageData(filename: card.customImageFilename)
            let recordDTOs = card.records.map { rec in
                BackupRecordDTO(
                    id: rec.id,
                    amount: rec.amount,
                    date: rec.date,
                    merchant: rec.merchant,
                    categoryRaw: rec.categoryRaw,
                    entrySourceRaw: rec.entrySourceRaw,
                    transactionTypeRaw: rec.transactionType.rawValue,
                    swipeCount: rec.swipeCount,
                    isRefund: rec.isRefund,
                    notes: rec.notes,
                    createdAt: rec.createdAt
                )
            }
            return BackupCardDTO(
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
                customImageBase64: imgData?.base64EncodedString(),
                customImageIsVertical: card.isVerticalFace,
                displayVerticalAsHorizontal: card.shouldDisplayAsHorizontal,
                sortOrder: card.sortOrder,
                isArchived: card.isArchived,
                notes: card.notes,
                createdAt: card.createdAt,
                secret: secret,
                records: recordDTOs
            )
        }

        let reminderDTOs: [BackupReminderDTO] = reminders.map { rem in
            BackupReminderDTO(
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

        let payload = BackupPayload(
            exportedAt: Date(),
            includesSecrets: includeSecrets,
            cards: cardDTOs,
            reminders: reminderDTOs
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let rawPayloadData = try encoder.encode(payload)

        let trimmedPass = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let envelope: BackupEnvelope
        if !trimmedPass.isEmpty {
            let salt = randomSalt(length: 16)
            let key = deriveKey(passphrase: trimmedPass, salt: salt)
            let sealed = try AES.GCM.seal(rawPayloadData, using: key)
            guard let combined = sealed.combined else {
                throw BackupError.invalidFormat
            }
            envelope = BackupEnvelope(
                formatVersion: 1,
                isEncrypted: true,
                saltBase64: salt.base64EncodedString(),
                payloadBase64: combined.base64EncodedString()
            )
        } else {
            envelope = BackupEnvelope(
                formatVersion: 1,
                isEncrypted: false,
                saltBase64: nil,
                payloadBase64: rawPayloadData.base64EncodedString()
            )
        }

        let envEncoder = JSONEncoder()
        envEncoder.outputFormatting = [.prettyPrinted]
        return try envEncoder.encode(envelope)
    }

    static func isBackupEncrypted(data: Data) throws -> Bool {
        let envelope = try JSONDecoder().decode(BackupEnvelope.self, from: data)
        return envelope.isEncrypted
    }

    static func decodeBackup(data: Data, passphrase: String?) throws -> BackupPayload {
        guard let envelope = try? JSONDecoder().decode(BackupEnvelope.self, from: data),
              let payloadData = Data(base64Encoded: envelope.payloadBase64) else {
            throw BackupError.invalidFormat
        }

        let plainData: Data
        if envelope.isEncrypted {
            let trimmed = passphrase?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty,
                  let saltB64 = envelope.saltBase64,
                  let salt = Data(base64Encoded: saltB64) else {
                throw BackupError.decryptionFailed
            }
            let key = deriveKey(passphrase: trimmed, salt: salt)
            do {
                let box = try AES.GCM.SealedBox(combined: payloadData)
                plainData = try AES.GCM.open(box, using: key)
            } catch {
                throw BackupError.decryptionFailed
            }
        } else {
            plainData = payloadData
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(BackupPayload.self, from: plainData)
        } catch {
            throw BackupError.invalidFormat
        }
    }

    @MainActor
    static func applyRestore(
        payload: BackupPayload,
        mode: RestoreMode,
        context: ModelContext,
        secretStore: SecretStoring = KeychainSecretStore.shared,
        faceStorage: CardFaceStorage = CardFaceStorage.shared
    ) throws -> RestoreSummary {
        let existingCards = (try? context.fetch(FetchDescriptor<BankCard>())) ?? []
        let existingRecords = (try? context.fetch(FetchDescriptor<SpendingRecord>())) ?? []
        let existingReminders = (try? context.fetch(FetchDescriptor<CardReminder>())) ?? []

        if mode == .replaceAll {
            for card in existingCards {
                secretStore.delete(for: card.id)
                faceStorage.deleteImage(filename: card.customImageFilename)
                context.delete(card)
            }
            for rem in existingReminders {
                context.delete(rem)
            }
            try context.save()
        }

        var cardsById = Dictionary(uniqueKeysWithValues: (mode == .replaceAll ? [] : existingCards).map { ($0.id, $0) })
        var recordIds = Set((mode == .replaceAll ? [] : existingRecords).map(\.id))
        var remindersById = Dictionary(uniqueKeysWithValues: (mode == .replaceAll ? [] : existingReminders).map { ($0.id, $0) })

        var cardsCount = 0
        var recordsCount = 0
        var remindersCount = 0

        for dto in payload.cards {
            let targetCard: BankCard
            if let existing = cardsById[dto.id] {
                existing.bankName = dto.bankName
                existing.cardName = dto.cardName
                existing.cardTypeRaw = dto.cardTypeRaw
                existing.networkRaw = dto.networkRaw
                existing.lastFourDigits = dto.lastFourDigits
                existing.expiryDisplay = dto.expiryDisplay
                existing.openingBranch = dto.openingBranch
                existing.creditLimit = dto.creditLimit
                existing.temporaryLimit = dto.temporaryLimit
                existing.temporaryLimitExpiry = dto.temporaryLimitExpiry
                existing.billingDay = dto.billingDay
                existing.dueDay = dto.dueDay
                existing.dueDaysAfterBilling = dto.dueDaysAfterBilling
                existing.annualFeeAmount = dto.annualFeeAmount
                existing.annualFeeTargetSwipes = dto.annualFeeTargetSwipes
                existing.annualFeeCycleStartMonth = dto.annualFeeCycleStartMonth
                existing.themePresetId = dto.themePresetId
                existing.customImageFilename = dto.customImageFilename
                existing.customImageIsVertical = dto.customImageIsVertical ?? false
                existing.displayVerticalAsHorizontal = dto.displayVerticalAsHorizontal ?? false
                existing.sortOrder = dto.sortOrder
                existing.isArchived = dto.isArchived
                existing.notes = dto.notes
                targetCard = existing
            } else {
                let newCard = BankCard(
                    id: dto.id,
                    bankName: dto.bankName,
                    cardName: dto.cardName,
                    cardType: CardType(rawValue: dto.cardTypeRaw) ?? .credit,
                    network: CardNetwork(rawValue: dto.networkRaw) ?? .unionPay,
                    lastFourDigits: dto.lastFourDigits,
                    expiryDisplay: dto.expiryDisplay,
                    openingBranch: dto.openingBranch,
                    creditLimit: dto.creditLimit,
                    temporaryLimit: dto.temporaryLimit,
                    temporaryLimitExpiry: dto.temporaryLimitExpiry,
                    billingDay: dto.billingDay,
                    dueDay: dto.dueDay,
                    dueDaysAfterBilling: dto.dueDaysAfterBilling,
                    annualFeeAmount: dto.annualFeeAmount,
                    annualFeeTargetSwipes: dto.annualFeeTargetSwipes,
                    annualFeeCycleStartMonth: dto.annualFeeCycleStartMonth,
                    themePresetId: dto.themePresetId,
                    customImageFilename: dto.customImageFilename,
                    customImageIsVertical: dto.customImageIsVertical ?? false,
                    displayVerticalAsHorizontal: dto.displayVerticalAsHorizontal ?? false,
                    sortOrder: dto.sortOrder,
                    isArchived: dto.isArchived,
                    notes: dto.notes,
                    createdAt: dto.createdAt
                )
                context.insert(newCard)
                cardsById[dto.id] = newCard
                targetCard = newCard
            }
            cardsCount += 1

            if let filename = dto.customImageFilename,
               let b64 = dto.customImageBase64,
               let imgData = Data(base64Encoded: b64) {
                try? faceStorage.saveRawImageData(imgData, filename: filename)
            }

            // Preserve existing Keychain secrets in merge mode when backup omits secrets
            if let secret = dto.secret {
                try secretStore.save(secret, for: dto.id)
            }

            for rdto in dto.records {
                if recordIds.contains(rdto.id) { continue }
                let rec = SpendingRecord(
                    id: rdto.id,
                    card: targetCard,
                    amount: rdto.amount,
                    date: rdto.date,
                    merchant: rdto.merchant,
                    category: SpendingCategory(rawValue: rdto.categoryRaw) ?? .other,
                    entrySource: EntrySource(rawValue: rdto.entrySourceRaw) ?? .manual,
                    transactionType: rdto.transactionTypeRaw.flatMap(TransactionType.init(rawValue:)),
                    swipeCount: rdto.swipeCount,
                    isRefund: rdto.isRefund,
                    notes: rdto.notes,
                    createdAt: rdto.createdAt
                )
                context.insert(rec)
                recordIds.insert(rdto.id)
                recordsCount += 1
            }
        }

        for rdto in payload.reminders ?? [] {
            if let existing = remindersById[rdto.id] {
                existing.title = rdto.title
                existing.detail = rdto.detail
                existing.bankName = rdto.bankName
                existing.cardId = rdto.cardId
                existing.scheduleTypeRaw = rdto.scheduleTypeRaw
                existing.weekday = rdto.weekday
                existing.dayOfMonth = rdto.dayOfMonth
                existing.monthOfYear = rdto.monthOfYear
                existing.onceDate = rdto.onceDate
                existing.hour = rdto.hour
                existing.minute = rdto.minute
                existing.isEnabled = rdto.isEnabled
                existing.targetCount = rdto.targetCount
                existing.completedCount = rdto.completedCount
                existing.spendingTargetCents = rdto.spendingTargetCents
                existing.templateId = rdto.templateId
            } else {
                let newRem = CardReminder(
                    id: rdto.id,
                    title: rdto.title,
                    detail: rdto.detail,
                    bankName: rdto.bankName,
                    cardId: rdto.cardId,
                    scheduleType: ReminderScheduleType(rawValue: rdto.scheduleTypeRaw) ?? .monthly,
                    weekday: rdto.weekday,
                    dayOfMonth: rdto.dayOfMonth,
                    monthOfYear: rdto.monthOfYear,
                    onceDate: rdto.onceDate,
                    hour: rdto.hour,
                    minute: rdto.minute,
                    isEnabled: rdto.isEnabled,
                    targetCount: rdto.targetCount,
                    completedCount: rdto.completedCount,
                    spendingTargetAmount: rdto.spendingTargetCents.map { Decimal($0) / 100 },
                    templateId: rdto.templateId,
                    createdAt: rdto.createdAt
                )
                context.insert(newRem)
                remindersById[rdto.id] = newRem
            }
            remindersCount += 1
        }

        try context.save()
        return RestoreSummary(cardsImported: cardsCount, recordsImported: recordsCount, remindersImported: remindersCount)
    }

    private static func randomSalt(length: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return Data(bytes)
    }

    private static func deriveKey(passphrase: String, salt: Data) -> SymmetricKey {
        let passData = Data(passphrase.utf8)
        var current = Data(SHA256.hash(data: salt + passData))
        for _ in 1..<kdfIterations {
            current = Data(SHA256.hash(data: current + salt))
        }
        return SymmetricKey(data: current)
    }
}

extension UTType {
    static let cardVaultBackup = UTType(exportedAs: "com.personal.cardvault.backup")
}

struct CardVaultBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.cardVaultBackup, .json, .data] }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
