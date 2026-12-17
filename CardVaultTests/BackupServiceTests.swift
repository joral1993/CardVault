import SwiftData
import XCTest
@testable import CardVault

final class BackupServiceTests: XCTestCase {
    @MainActor
    func testEncryptedBackupRoundTripAndWrongPassphraseFails() throws {
        let secretStore = InMemorySecretStore()
        let faceStorage = CardFaceStorage(baseDirectory: FileManager.default.temporaryDirectory)
        let card = BankCard(bankName: "招商银行", cardName: "经典白", lastFourDigits: "8848")
        try secretStore.save(CardSecretPayload(fullCardNumber: "6225880112348848", cvv: "123", pinOrSecretNote: "查询密码"), for: card.id)

        let data = try BackupService.exportBackup(
            cards: [card],
            includeSecrets: true,
            passphrase: "my-secret-pass",
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        XCTAssertTrue(try BackupService.isBackupEncrypted(data: data))

        XCTAssertThrowsError(try BackupService.decodeBackup(data: data, passphrase: "wrong-password"))

        let decoded = try BackupService.decodeBackup(data: data, passphrase: "my-secret-pass")
        XCTAssertEqual(decoded.cards.count, 1)
        XCTAssertEqual(decoded.cards[0].secret?.fullCardNumber, "6225880112348848")
        XCTAssertEqual(decoded.cards[0].secret?.cvv, "123")
    }

    @MainActor
    func testSecretlessBackupMergePreservesLocalKeychainSecrets() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, CardReminder.self, configurations: config)
        let context = container.mainContext
        let secretStore = InMemorySecretStore()
        let faceStorage = CardFaceStorage(baseDirectory: FileManager.default.temporaryDirectory)

        let cardId = UUID()
        let localCard = BankCard(id: cardId, bankName: "建设银行", cardName: "大山白", lastFourDigits: "4321")
        context.insert(localCard)
        try context.save()
        try secretStore.save(CardSecretPayload(fullCardNumber: "6227000011114321", cvv: "999", pinOrSecretNote: nil), for: cardId)

        // Export WITHOUT secrets
        let plainData = try BackupService.exportBackup(
            cards: [localCard],
            includeSecrets: false,
            passphrase: nil,
            secretStore: secretStore,
            faceStorage: faceStorage
        )
        let payload = try BackupService.decodeBackup(data: plainData, passphrase: nil)
        XCTAssertNil(payload.cards[0].secret)

        // Merge restore must NOT wipe existing local Keychain secret
        _ = try BackupService.applyRestore(
            payload: payload,
            mode: .merge,
            context: context,
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        let preserved = secretStore.load(for: cardId)
        XCTAssertEqual(preserved?.fullCardNumber, "6227000011114321")
        XCTAssertEqual(preserved?.cvv, "999")
    }

    @MainActor
    func testBackupAndRestorePreservesCustomReminders() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container1 = try ModelContainer(for: BankCard.self, SpendingRecord.self, CardReminder.self, configurations: config)
        let ctx1 = container1.mainContext
        let secretStore = InMemorySecretStore()
        let faceStorage = CardFaceStorage(baseDirectory: FileManager.default.temporaryDirectory)

        let card = BankCard(bankName: "农业银行", cardName: "精粹白", lastFourDigits: "9578")
        let reminder = CardReminder(
            title: "农行苏州本地专区抢券",
            detail: "每月1日10点掌银本地优惠",
            bankName: "农业银行",
            cardId: card.id,
            scheduleType: .monthly,
            dayOfMonth: 1,
            hour: 9,
            minute: 58,
            targetCount: 4,
            completedCount: 2,
            spendingTargetAmount: Decimal(5000)
        )
        ctx1.insert(card)
        ctx1.insert(reminder)
        try ctx1.save()

        let data = try BackupService.exportBackup(
            cards: [card],
            reminders: [reminder],
            includeSecrets: false,
            passphrase: nil,
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        // Restore into a fresh in-memory database (simulating reinstall)
        let container2 = try ModelContainer(for: BankCard.self, SpendingRecord.self, CardReminder.self, configurations: config)
        let ctx2 = container2.mainContext
        let decoded = try BackupService.decodeBackup(data: data, passphrase: nil)
        let summary = try BackupService.applyRestore(
            payload: decoded,
            mode: .replaceAll,
            context: ctx2,
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        XCTAssertEqual(summary.cardsImported, 1)
        XCTAssertEqual(summary.remindersImported, 1)

        let restoredReminders = try ctx2.fetch(FetchDescriptor<CardReminder>())
        XCTAssertEqual(restoredReminders.count, 1)
        XCTAssertEqual(restoredReminders[0].title, "农行苏州本地专区抢券")
        XCTAssertEqual(restoredReminders[0].completedCount, 2)
        XCTAssertEqual(restoredReminders[0].spendingTargetAmount, Decimal(5000))
    }
}
