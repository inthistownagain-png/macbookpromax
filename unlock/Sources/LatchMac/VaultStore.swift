import CryptoKit
import Foundation
import LatchCore
import LocalAuthentication
import Security

/// Saves the sealed vault in the login keychain. The key that opens it never leaves the
/// Secure Enclave and only works after Touch ID or the Mac password.
struct VaultStore: Sendable {
    enum Failure: LocalizedError {
        case noSecureEnclave, keychain(OSStatus)
        var errorDescription: String? {
            switch self {
            case .noSecureEnclave:
                "This Mac has no Secure Enclave, so the password can't be stored safely."
            case .keychain(let status):
                "The keychain refused the request: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")"
            }
        }
    }

    private struct Record: Codable {
        /// Encrypted by the Secure Enclave. Useless on any other Mac.
        var enclaveKey: Data
        var publicKey: Data
        var vault: SealedVault
    }

    var service = "app.facelatch.vault"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "vault"]
    }

    static var isSupported: Bool { SecureEnclave.isAvailable }

    /// Checks for the item without reading its contents.
    var exists: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess }

    /// Saves without a prompt: sealing needs only the public key.
    func save(_ contents: VaultContents) throws {
        guard Self.isSupported else { throw Failure.noSecureEnclave }
        var record: Record
        if let old = try read() {
            let publicKey = try P256.KeyAgreement.PublicKey(x963Representation: old.publicKey)
            record = old
            record.vault = try SealedVault.seal(contents, to: publicKey)
        } else {
            var error: Unmanaged<CFError>?
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], &error)
            else { throw error!.takeRetainedValue() as Error }
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            record = Record(enclaveKey: key.dataRepresentation, publicKey: key.publicKey.x963Representation,
                            vault: try SealedVault.seal(contents, to: key.publicKey))
        }
        try write(JSONEncoder().encode(record))
    }

    /// Shows the Touch ID or password prompt. Blocks, so call it off the main thread.
    func open(reason: String) throws -> VaultContents? {
        guard let record = try read() else { return nil }
        let context = LAContext()
        context.localizedReason = reason
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: record.enclaveKey, authenticationContext: context)
        return try record.vault.open(recipient: key.publicKey) { try key.sharedSecretFromKeyAgreement(with: $0) }
    }

    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }

    private func read() throws -> Record? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure.keychain(status) }
        return try JSONDecoder().decode(Record.self, from: data)
    }

    private func write(_ data: Data) throws {
        let change = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrLabel as String] = "FaceLatch vault"
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }
}
