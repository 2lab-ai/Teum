import Foundation
import TeumCore

/// Derive the backup key once and reuse it for every file in a transfer.
public final class EncryptionAdapter: EncryptionServiceProtocol {
    private let codec: BackupCodec

    public init(seedWords: [String]) throws {
        codec = try BackupCodec(seed: seedWords.joined(separator: " "))
    }

    public func encrypt(_ data: Data) -> Data? {
        do {
            let out = try codec.seal(data)
            MonoLogger.sync.debug("[EncryptAdapter] Encrypted \(data.count) -> \(out.count) bytes")
            return out
        } catch {
            MonoLogger.sync.error("[EncryptAdapter] AES encryption failed")
            return nil
        }
    }

    public func decrypt(_ data: Data) -> Data {
        if let decrypted = try? codec.open(data) {
            MonoLogger.sync.debug("[EncryptAdapter] Decrypted \(data.count) bytes")
            return decrypted
        }
        MonoLogger.sync.error("[EncryptAdapter] AES decryption failed")
        return Data()
    }

    /// Decrypt data with proper error handling (throwing version)
    public func decryptThrowing(_ data: Data) throws -> Data {
        try codec.open(data)
    }
}
