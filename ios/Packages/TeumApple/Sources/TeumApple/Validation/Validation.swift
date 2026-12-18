import Foundation

/// A container for schema validation outcomes.
///
/// - errors: This array aggregates all issues discovered during validation, and may include
///   warnings, soft corrections (e.g., sanitized filenames, clamped values), and hard errors.
///   Callers should not assume that any entry implies the value is unusable; many entries are
///   informational. Review messages to decide on severity as appropriate for the context.
/// - value: The (possibly corrected) value produced by the validator. This may be non-nil even
///   when `errors` is non-empty, meaning the value is acceptable but was fixed/sanitized.
/// - isValid: Convenience flag indicating the strict condition where there are no errors and a
///   value is present. Many consumers prefer to proceed when `value != nil` and log `errors`.
public struct ValidationResult<T> {
    public let value: T?
    public let errors: [String]
    public var isValid: Bool { errors.isEmpty && value != nil }

    public init(value: T?, errors: [String] = []) {
        self.value = value
        self.errors = errors
    }
}

public enum Validators {
    /// Sanitize a filename to avoid path traversal and illegal characters
    public static func sanitizeFileName(_ name: String) -> String {
        // First trim whitespace
        var sanitized = name.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check for empty/whitespace-only strings
        if sanitized.isEmpty {
            return "unknown"
        }

        // Remove parent directory references
        sanitized = sanitized.replacingOccurrences(of: "..", with: "")

        // Replace path separators
        sanitized = sanitized.replacingOccurrences(of: "/", with: "_")
        sanitized = sanitized.replacingOccurrences(of: "\\", with: "_")

        // Clean up multiple underscores that might result from path replacement
        while sanitized.contains("__") {
            sanitized = sanitized.replacingOccurrences(of: "__", with: "_")
        }

        // Remove leading/trailing underscores
        sanitized = sanitized.trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        // Final check for empty result
        if sanitized.isEmpty {
            sanitized = "unknown"
        }

        return sanitized
    }

    public static func isValidUUIDString(_ string: String?) -> Bool {
        guard let string else { return false }
        return UUID(uuidString: string) != nil
    }
}

public extension Array {
    /// Validate and sanitize an array using a validator function
    func validated<U>(_ validator: (Element) -> ValidationResult<U>) -> (items: [U], errors: [String]) {
        var results: [U] = []
        var errors: [String] = []
        for item in self {
            let result = validator(item)
            if let validValue = result.value { results.append(validValue) }
            if !result.errors.isEmpty { errors.append(contentsOf: result.errors) }
        }
        return (results, errors)
    }
}

public extension Dictionary where Value: Any {
    /// Validate and sanitize a dictionary's values using a validator function, preserving keys
    func validatedValues<U>(_ validator: (Value) -> ValidationResult<U>) -> (items: [Key: U], errors: [String]) where Key: Hashable {
        var results: [Key: U] = [:]
        var errors: [String] = []
        for (key, value) in self {
            let result = validator(value)
            if let validValue = result.value { results[key] = validValue }
            if !result.errors.isEmpty { errors.append(contentsOf: result.errors) }
        }
        return (results, errors)
    }
}
