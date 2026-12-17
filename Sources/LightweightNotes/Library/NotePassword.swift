import CommonCrypto
import CryptoKit
import Foundation

/// Database format 1 uses a distinct 128-bit salt per note and AES-GCM with a
/// fresh nonce on every save. Bind the ciphertext to its note identifier.
struct NotePassword {
    let salt: Data
    private let key: SymmetricKey

    init(_ password: String, salt: Data? = nil) throws {
        guard !password.isEmpty else { throw LibraryError("Enter a password.") }
        let salt = salt ?? SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        var bytes = [UInt8](repeating: 0, count: 32)
        let result = password.withCString { characters in
            salt.withUnsafeBytes { buffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), characters, password.utf8.count,
                    buffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &bytes, 32
                )
            }
        }
        guard result == kCCSuccess else { throw LibraryError("Could not create an encryption key.") }
        self.salt = salt
        key = SymmetricKey(data: bytes)
    }

    func encrypt(_ data: Data, id: UUID) throws -> Data {
        let box = try AES.GCM.seal(data, using: key, authenticating: Data(id.uuidString.utf8))
        guard let combined = box.combined else { throw LibraryError("Could not encrypt this note.") }
        return combined
    }

    func decrypt(_ data: Data, id: UUID) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: data)
            return try AES.GCM.open(box, using: key, authenticating: Data(id.uuidString.utf8))
        } catch {
            throw LibraryError("The password is incorrect or the saved note is damaged.")
        }
    }
}
