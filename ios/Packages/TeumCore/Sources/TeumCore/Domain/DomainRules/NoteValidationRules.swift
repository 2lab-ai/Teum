import Foundation

/// Domain rules for note validation and business logic
public enum NoteValidationRules {
    /// Maximum character count for a note
    public static let maxCharacterCount = 10000

    /// Validate note text
    public static func validateNoteText(_ text: String) -> ValidationResult {
        if text.count > maxCharacterCount {
            return .failure(.exceedsMaxLength)
        }
        return .success
    }

    /// Validation result type
    public enum ValidationResult: Equatable {
        case success
        case failure(ValidationError)
    }

    /// Validation error types
    public enum ValidationError: Error, LocalizedError, Equatable {
        case exceedsMaxLength

        public var errorDescription: String? {
            switch self {
            case .exceedsMaxLength:
                "Note exceeds maximum length of \(NoteValidationRules.maxCharacterCount) characters"
            }
        }
    }
}
