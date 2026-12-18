import Foundation
import TeumNative

/// Swift interface to the shared seed, key derivation and authenticated file format.
public struct BackupCodec: Sendable {
    private let key: Data

    public enum Error: Swift.Error {
        case invalidResponse
        case encryptionFailed
        case authenticationFailed
    }

    public static func generateSeed() throws -> String {
        guard let seed = try TeumBridge.call("backup.generate")["seed"] as? String else {
            throw Error.invalidResponse
        }
        return seed
    }

    /// Returns the normalized sentence only when all twenty words belong to the word list.
    public static func validatedSeed(_ input: String) -> String? {
        guard let result = try? TeumBridge.call("backup.validate", ["seed": input]),
              result["valid"] as? Bool == true else { return nil }
        return result["seed"] as? String
    }

    public init(seed: String) throws {
        guard let encoded = try TeumBridge.call("backup.derive", ["seed": seed])["key"] as? String,
              let bytes = Data(base64Encoded: encoded), bytes.count == 32 else {
            throw Error.invalidResponse
        }
        key = bytes
    }

    public func seal(_ data: Data) throws -> Data {
        try transform(data, encrypt: true)
    }

    public func open(_ data: Data) throws -> Data {
        try transform(data, encrypt: false)
    }

    /// The native operation writes the result into the same buffer, including for large attachments.
    private func transform(_ data: Data, encrypt: Bool) throws -> Data {
        let overhead = Int(TEUM_BACKUP_OVERHEAD)
        guard encrypt || data.count >= overhead else { throw Error.authenticationFailed }
        var buffer = data
        if encrypt { buffer.count += overhead }
        let success = key.withUnsafeBytes { keyBytes in
            buffer.withUnsafeMutableBytes { bytes in
                teum_backup_crypt(
                    encrypt ? 1 : 0,
                    keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count,
                    bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count
                )
            }
        }
        guard success == 1 else { throw encrypt ? Error.encryptionFailed : Error.authenticationFailed }
        if !encrypt { buffer.removeLast(overhead) }
        return buffer
    }
}
