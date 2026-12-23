#if canImport(CryptoKit)
import CryptoKit
import Foundation

/// The secret contents. Password and faces are sealed together on purpose: nobody can swap in
/// another face without already knowing the password.
public struct VaultContents: Codable, Equatable, Sendable {
    public var password: String
    public var faces: [SavedFace]
    public init(password: String, faces: [SavedFace]) { self.password = password; self.faces = faces }
}

/// Contents encrypted to a public key. Only the matching private key can open it, and in the
/// app that key lives in the Secure Enclave and needs Touch ID or the Mac password.
/// Scheme: one-time P-256 key agreement, HKDF-SHA256, AES-256-GCM.
public struct SealedVault: Codable, Equatable, Sendable {
    public enum Failure: Error { case unsupportedVersion, damaged }
    static let currentVersion = 1

    let version: Int
    let oneTimeKey: Data
    let box: Data

    public static func seal(_ contents: VaultContents,
                            to recipient: P256.KeyAgreement.PublicKey) throws -> SealedVault {
        let oneTime = P256.KeyAgreement.PrivateKey()
        let shared = try oneTime.sharedSecretFromKeyAgreement(with: recipient)
        let publicData = oneTime.publicKey.x963Representation
        var plain = try JSONEncoder().encode(contents)
        defer { plain.resetBytes(in: 0..<plain.count) }
        let sealed = try AES.GCM.seal(plain, using: key(shared, publicData),
                                      authenticating: header(recipient))
        guard let combined = sealed.combined else { throw Failure.damaged }
        return SealedVault(version: currentVersion, oneTimeKey: publicData, box: combined)
    }

    /// `agree` runs the private-key step. In the app this is where Touch ID appears.
    public func open(recipient: P256.KeyAgreement.PublicKey,
                     agree: (P256.KeyAgreement.PublicKey) throws -> SharedSecret) throws -> VaultContents {
        guard version == Self.currentVersion else { throw Failure.unsupportedVersion }
        let sender = try P256.KeyAgreement.PublicKey(x963Representation: oneTimeKey)
        let shared = try agree(sender)
        var plain = try AES.GCM.open(AES.GCM.SealedBox(combined: box),
                                     using: Self.key(shared, oneTimeKey),
                                     authenticating: Self.header(recipient))
        defer { plain.resetBytes(in: 0..<plain.count) }
        return try JSONDecoder().decode(VaultContents.self, from: plain)
    }

    private static func key(_ shared: SharedSecret, _ salt: Data) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt,
                                       sharedInfo: Data("FaceLatch vault key".utf8), outputByteCount: 32)
    }
    private static func header(_ recipient: P256.KeyAgreement.PublicKey) -> Data {
        Data("FaceLatch vault v\(currentVersion)".utf8) + recipient.x963Representation
    }
}
#endif
