import Foundation
import LocalAuthentication
import Security

struct CardSecretPayload: Codable, Equatable {
    var fullCardNumber: String?
    var cvv: String?
    var pinOrSecretNote: String?

    var isEmpty: Bool {
        let num = fullCardNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let c = cvv?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pin = pinOrSecretNote?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return num.isEmpty && c.isEmpty && pin.isEmpty
    }
}

protocol SecretStoring {
    func save(_ payload: CardSecretPayload, for cardId: UUID) throws
    func load(for cardId: UUID) -> CardSecretPayload?
    func delete(for cardId: UUID)
}

enum KeychainError: Error, LocalizedError {
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain 操作失败（状态码：\(status)）"
        }
    }
}

final class KeychainSecretStore: SecretStoring {
    static let shared = KeychainSecretStore()
    private let service = "com.personal.cardvault.secrets"

    func save(_ payload: CardSecretPayload, for cardId: UUID) throws {
        if payload.isEmpty {
            delete(for: cardId)
            return
        }
        let data = try JSONEncoder().encode(payload)
        let account = cardId.uuidString
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func load(for cardId: UUID) -> CardSecretPayload? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cardId.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(CardSecretPayload.self, from: data)
    }

    func delete(for cardId: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cardId.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}

final class InMemorySecretStore: SecretStoring {
    private var storage: [UUID: CardSecretPayload] = [:]

    func save(_ payload: CardSecretPayload, for cardId: UUID) throws {
        if payload.isEmpty {
            storage.removeValue(forKey: cardId)
        } else {
            storage[cardId] = payload
        }
    }

    func load(for cardId: UUID) -> CardSecretPayload? {
        storage[cardId]
    }

    func delete(for cardId: UUID) {
        storage.removeValue(forKey: cardId)
    }
}

final class BiometricAuthService {
    static let shared = BiometricAuthService()

    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
