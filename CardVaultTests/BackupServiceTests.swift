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
        let container = try ModelContainer(for: BankCard.self, SpendingRecord.self, configurations: config)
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
}
