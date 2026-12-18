#if !EXTENSION
    import CryptoKit
    import Foundation
    #if os(iOS)
        import UIKit
    #endif

    /// Structure for the .2lab-backup.json marker file
    /// This file is stored in backup repositories to identify them and provide metadata.
    /// Security: The JSON produced here is encrypted at rest in the repository; the plaintext
    ///           data contains no sensitive information and is only used prior to encryption.
    public struct BackupMarkerFile: Codable {
        /// Marker file format version (for compatibility checking)
        public let version: String

        /// App version (for compatibility checking)
        public let appVersion: String

        /// Platform identifier
        public let platform: String

        /// Backup creation timestamp
        public let createdAt: Date

        /// Hashed app identifier (anonymized)
        public let appIdentifierHash: String

        /// Type of backup
        public let backupType: BackupType

        /// Encryption information (algorithms only, no keys or sensitive data)
        public let encryption: EncryptionInfo

        public enum BackupType: String, Codable {
            case full
            case incremental
            case manual
            case automatic
        }

        public struct EncryptionInfo: Codable {
            public let algorithm: String
            public let keyDerivation: String
            public let seedVersion: String

            public init() {
                algorithm = "AES-256-GCM"
                keyDerivation = "BIP39"
                seedVersion = "1.0"
            }
        }

        public init(backupType: BackupType = .automatic) {
            // Align marker schema version with backup metadata schema
            version = SyncFormatVersion.manifest
            appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
            platform = "iOS"
            createdAt = Date()

            // Create anonymized app identifier hash
            // Uses bundle identifier + vendor ID to create unique but non-reversible hash
            let bundleId = Bundle.main.bundleIdentifier ?? "unknown"
            #if os(iOS)
                let vendorId = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
            #else
                let vendorId = UUID().uuidString
            #endif
            let combinedId = "\(bundleId):\(vendorId)"
            let hashData = SHA256.hash(data: Data(combinedId.utf8))
            appIdentifierHash = hashData.compactMap { String(format: "%02x", $0) }.joined().prefix(16).lowercased()

            self.backupType = backupType
            encryption = EncryptionInfo()
        }

        /// Create marker file data (plaintext JSON prior to encryption)
        /// - Returns: JSON data containing only non-sensitive backup metadata
        /// - Note: The resulting file content uploaded to GitHub is encrypted with the user's seed.
        public func toData() throws -> Data {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        }

        /// Parse marker file from data
        /// - Parameter data: JSON data containing backup marker information
        /// - Returns: Decoded BackupMarkerFile instance
        public static func from(data: Data) throws -> BackupMarkerFile {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(BackupMarkerFile.self, from: data)
        }

        /// Security Considerations:
        /// - No personal identifiable information (PII) is stored
        /// - Device ID and name have been removed for privacy
        /// - App identifier is hashed to prevent reverse engineering
        /// - Only contains metadata necessary for backup compatibility checking
        /// - The file is uploaded encrypted in the repository
    }

#endif // !EXTENSION
