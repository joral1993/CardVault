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
        let store = VaultStore.inMemory()
        let secretStore = InMemorySecretStore()
        let faceStorage = CardFaceStorage(baseDirectory: FileManager.default.temporaryDirectory)

        let cardId = UUID()
        let localCard = BankCard(id: cardId, bankName: "建设银行", cardName: "大山白", lastFourDigits: "4321")
        store.addCard(localCard)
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
            store: store,
            secretStore: secretStore,
            faceStorage: faceStorage
        )

        let preserved = secretStore.load(for: cardId)
        XCTAssertEqual(preserved?.fullCardNumber, "6227000011114321")
        XCTAssertEqual(preserved?.cvv, "999")
    }

    @MainActor
    func testVaultStoreJsonPersistenceRoundTripRestoresRelationships() throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("cardvault_test_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store1 = VaultStore(storageURL: tempURL)
        let card = BankCard(bankName: "农业银行", cardName: "万事达昆明", lastFourDigits: "9578")
        store1.addCard(card)
        let rec = SpendingRecord(card: card, amount: Decimal(string: "666.00")!, merchant: "晨光文具")
        store1.addRecord(rec, to: card)
        let rem = CardReminder(title: "农行返现", bankName: "农业银行", cardId: card.id)
        store1.addReminder(rem)

        let store2 = VaultStore(storageURL: tempURL)
        XCTAssertEqual(store2.cards.count, 1)
        XCTAssertEqual(store2.records.count, 1)
        XCTAssertEqual(store2.reminders.count, 1)
        XCTAssertEqual(store2.cards[0].records.count, 1)
        XCTAssertEqual(store2.records[0].card?.id, card.id)
        XCTAssertEqual(store2.records[0].amount, Decimal(666))
    }
}
