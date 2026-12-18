#if os(iOS) && !EXTENSION
    import CryptoKit
    import Foundation

    /// Utility for comparing file contents to avoid unnecessary writes
    /// Uses SHA-256 hashing for efficient comparison
    public final class FileContentComparator {
        // MARK: - Singleton

        public static let shared = FileContentComparator()

        private init() {}

        // MARK: - Public Methods

        /// Check if file content would change if written
        /// - Parameters:
        ///   - newData: The new data to potentially write
        ///   - filePath: The path to the existing file
        /// - Returns: true if the content would change, false if identical
        public func contentWouldChange(newData: Data, at filePath: String) -> Bool {
            guard FileManager.default.fileExists(atPath: filePath) else {
                // File doesn't exist, so writing would create new content
                return true
            }

            do {
                let existingData = try Data(contentsOf: URL(fileURLWithPath: filePath))
                return !areContentsIdentical(existingData, newData)
            } catch {
                // Error reading file, assume content would change
                return true
            }
        }

        /// Check if file content would change if written (URL version)
        /// - Parameters:
        ///   - newData: The new data to potentially write
        ///   - fileURL: The URL to the existing file
        /// - Returns: true if the content would change, false if identical
        public func contentWouldChange(newData: Data, at fileURL: URL) -> Bool {
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                // File doesn't exist, so writing would create new content
                return true
            }

            do {
                let existingData = try Data(contentsOf: fileURL)
                return !areContentsIdentical(existingData, newData)
            } catch {
                // Error reading file, assume content would change
                return true
            }
        }

        /// Write data to file only if content would change
        /// - Parameters:
        ///   - data: The data to write
        ///   - filePath: The path to write to
        ///   - options: Data writing options
        /// - Returns: true if file was written, false if skipped due to identical content
        @discardableResult
        public func writeIfChanged(
            _ data: Data,
            to filePath: String,
            options: Data.WritingOptions = []
        ) throws -> Bool {
            if !contentWouldChange(newData: data, at: filePath) {
                // Content is identical, skip write
                return false
            }

            // Content differs or file doesn't exist, perform write
            try data.write(to: URL(fileURLWithPath: filePath), options: options)
            return true
        }

        /// Write data to file only if content would change (URL version)
        /// - Parameters:
        ///   - data: The data to write
        ///   - fileURL: The URL to write to
        ///   - options: Data writing options
        /// - Returns: true if file was written, false if skipped due to identical content
        @discardableResult
        public func writeIfChanged(
            _ data: Data,
            to fileURL: URL,
            options: Data.WritingOptions = []
        ) throws -> Bool {
            if !contentWouldChange(newData: data, at: fileURL) {
                // Content is identical, skip write
                return false
            }

            // Content differs or file doesn't exist, perform write
            try data.write(to: fileURL, options: options)
            return true
        }

        // MARK: - Private Methods

        /// Compare two data objects using SHA-256 hash
        /// - Parameters:
        ///   - data1: First data to compare
        ///   - data2: Second data to compare
        /// - Returns: true if the data objects are identical
        private func areContentsIdentical(_ data1: Data, _ data2: Data) -> Bool {
            // Quick check: if sizes differ, contents must differ
            if data1.count != data2.count {
                return false
            }

            // Use SHA-256 for efficient comparison of large files
            let hash1 = SHA256.hash(data: data1)
            let hash2 = SHA256.hash(data: data2)

            return hash1 == hash2
        }

        /// Calculate SHA-256 hash of data
        /// - Parameter data: The data to hash
        /// - Returns: Hex string representation of the hash
        public func sha256Hash(of data: Data) -> String {
            let hash = SHA256.hash(data: data)
            return hash.compactMap { String(format: "%02x", $0) }.joined()
        }

        /// Calculate SHA-256 hash of file
        /// - Parameter filePath: Path to the file
        /// - Returns: Hex string representation of the hash, or nil if file cannot be read
        public func sha256Hash(ofFileAt filePath: String) -> String? {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)) else {
                return nil
            }
            return sha256Hash(of: data)
        }

        /// Calculate SHA-256 hash of file (URL version)
        /// - Parameter fileURL: URL to the file
        /// - Returns: Hex string representation of the hash, or nil if file cannot be read
        public func sha256Hash(ofFileAt fileURL: URL) -> String? {
            guard let data = try? Data(contentsOf: fileURL) else {
                return nil
            }
            return sha256Hash(of: data)
        }
    }

    // MARK: - Extensions for Convenience

    public extension Data {
        /// Write to file only if content would change
        /// - Parameters:
        ///   - url: The URL to write to
        ///   - options: Writing options
        /// - Returns: true if file was written, false if skipped
        @discardableResult
        func writeIfChanged(to url: URL, options: Data.WritingOptions = []) throws -> Bool {
            try FileContentComparator.shared.writeIfChanged(self, to: url, options: options)
        }

        /// Calculate SHA-256 hash of this data
        var sha256Hash: String {
            FileContentComparator.shared.sha256Hash(of: self)
        }
    }

    public extension URL {
        /// Check if writing new data to this URL would change the file
        /// - Parameter newData: The data to potentially write
        /// - Returns: true if content would change
        func contentWouldChange(with newData: Data) -> Bool {
            FileContentComparator.shared.contentWouldChange(newData: newData, at: self)
        }

        /// Get SHA-256 hash of file at this URL
        var fileSHA256Hash: String? {
            FileContentComparator.shared.sha256Hash(ofFileAt: self)
        }
    }

#endif
