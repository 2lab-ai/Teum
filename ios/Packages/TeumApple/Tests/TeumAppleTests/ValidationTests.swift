import TeumCore
import Foundation
@testable import TeumApple
import Testing

@Suite("Validation System Tests")
struct ValidationTests {
    // MARK: - ValidationResult Tests

    @Test("ValidationResult isValid returns true when value exists and no errors")
    func validationResultIsValid() {
        let result = ValidationResult(value: "test", errors: [])
        #expect(result.isValid == true)
        #expect(result.value == "test")
        #expect(result.errors.isEmpty)
    }

    @Test("ValidationResult isValid returns false when value is nil")
    func validationResultIsInvalidWhenNil() {
        let result = ValidationResult<String>(value: nil, errors: [])
        #expect(result.isValid == false)
        #expect(result.value == nil)
    }

    @Test("ValidationResult isValid returns false when errors exist")
    func validationResultIsInvalidWithErrors() {
        let result = ValidationResult(value: "test", errors: ["Error 1", "Error 2"])
        #expect(result.isValid == false)
        #expect(result.errors.count == 2)
    }

    // MARK: - Filename Sanitization Tests

    @Test("Sanitize filename removes dangerous characters")
    func sanitizeFileNameRemovesDangerousCharacters() {
        let dangerous = "../../../etc/passwd"
        let sanitized = Validators.sanitizeFileName(dangerous)
        #expect(sanitized == "etc_passwd")
        #expect(!sanitized.contains(".."))
        #expect(!sanitized.contains("/"))
    }

    @Test("Sanitize filename handles path traversal attempts")
    func sanitizeFileNamePathTraversal() {
        let inputs = [
            "../../secret.txt": "secret.txt",
            "file/../../../etc/passwd": "file_etc_passwd",
            "normal.txt": "normal.txt",
            "path/to/file.txt": "path_to_file.txt",
            "back\\slash\\file.txt": "back_slash_file.txt",
        ]

        for (input, expected) in inputs {
            let result = Validators.sanitizeFileName(input)
            #expect(result == expected, "Failed for input: \(input)")
        }
    }

    @Test("Sanitize filename handles empty and whitespace strings")
    func sanitizeFileNameEmptyStrings() {
        #expect(Validators.sanitizeFileName("") == "unknown")
        #expect(Validators.sanitizeFileName("   ") == "unknown")
        #expect(Validators.sanitizeFileName("\n\t") == "unknown")
        #expect(Validators.sanitizeFileName("  \n  ") == "unknown")
    }

    @Test("Sanitize filename preserves valid characters")
    func sanitizeFileNamePreservesValidCharacters() {
        let validNames = [
            "file.txt",
            "my-document_v2.pdf",
            "2025-01-30_backup.zip",
            "file with spaces.doc",
            "特殊文字.txt",
            "émoji-🎵.mp3",
        ]

        for name in validNames {
            let result = Validators.sanitizeFileName(name)
            #expect(result == name.replacingOccurrences(of: "/", with: "_"))
        }
    }

    // MARK: - UUID Validation Tests

    @Test("UUID validation accepts valid UUIDs")
    func validUUIDStrings() {
        let validUUIDs = [
            "550e8400-e29b-41d4-a716-446655440000",
            "6BA7B810-9DAD-11D1-80B4-00C04FD430C8",
            "6ba7b810-9dad-11d1-80b4-00c04fd430c8",
            UUID().uuidString,
        ]

        for uuid in validUUIDs {
            #expect(Validators.isValidUUIDString(uuid) == true, "Failed for UUID: \(uuid)")
        }
    }

    @Test("UUID validation rejects invalid UUIDs")
    func invalidUUIDStrings() {
        let invalidUUIDs = [
            nil,
            "",
            "not-a-uuid",
            "550e8400-e29b-41d4-a716",
            "550e8400-e29b-41d4-a716-446655440000-extra",
            "XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX",
            "12345",
            "g50e8400-e29b-41d4-a716-446655440000",
        ]

        for uuid in invalidUUIDs {
            #expect(Validators.isValidUUIDString(uuid) == false, "Failed for input: \(String(describing: uuid))")
        }
    }

    // MARK: - Array Validation Tests

    @Test("Array validation filters and collects errors")
    func arrayValidation() {
        let numbers = ["1", "2", "abc", "4", "xyz"]

        let (results, errors) = numbers.validated { str in
            if let num = Int(str) {
                ValidationResult(value: num, errors: [])
            } else {
                ValidationResult<Int>(value: nil, errors: ["Invalid number: \(str)"])
            }
        }

        #expect(results == [1, 2, 4])
        #expect(errors.count == 2)
        #expect(errors.contains("Invalid number: abc"))
        #expect(errors.contains("Invalid number: xyz"))
    }

    @Test("Array validation preserves order")
    func arrayValidationPreservesOrder() {
        let items = ["c", "b", "a", "d"]

        let (results, _) = items.validated { item in
            ValidationResult(value: item.uppercased(), errors: [])
        }

        #expect(results == ["C", "B", "A", "D"])
    }

    // MARK: - Dictionary Validation Tests

    @Test("Dictionary validation filters values and collects errors")
    func dictionaryValidation() {
        let dict = ["a": "1", "b": "2", "c": "invalid", "d": "4"]

        let (results, errors) = dict.validatedValues { str in
            if let num = Int(str) {
                ValidationResult(value: num, errors: [])
            } else {
                ValidationResult<Int>(value: nil, errors: ["Invalid value: \(str)"])
            }
        }

        #expect(results.count == 3)
        #expect(results["a"] == 1)
        #expect(results["b"] == 2)
        #expect(results["d"] == 4)
        #expect(results["c"] == nil)
        #expect(errors.contains("Invalid value: invalid"))
    }

    @Test("Dictionary validation preserves keys")
    func dictionaryValidationPreservesKeys() {
        let dict = ["key1": "value1", "key2": "value2"]

        let (results, _) = dict.validatedValues { value in
            ValidationResult(value: value.uppercased(), errors: [])
        }

        #expect(results["key1"] == "VALUE1")
        #expect(results["key2"] == "VALUE2")
    }
}

// MARK: - Performance Tests

@Suite("Validation Performance Tests")
struct ValidationPerformanceTests {
    @Test("Filename sanitization performance with large dataset")
    func filenameSanitizationPerformance() {
        let largeDataset = (0 ..< 10000).map { "../file_\($0)/../../test.txt" }

        let startTime = Date()
        for filename in largeDataset {
            _ = Validators.sanitizeFileName(filename)
        }
        let elapsed = Date().timeIntervalSince(startTime)

        // Should process 10,000 filenames in under 1 second
        #expect(elapsed < 1.0, "Sanitization too slow: \(elapsed) seconds")
    }

    @Test("UUID validation performance with large dataset")
    func uUIDValidationPerformance() {
        let validUUIDs = (0 ..< 5000).map { _ in UUID().uuidString }
        let invalidUUIDs = (0 ..< 5000).map { "invalid-uuid-\($0)" }
        let allUUIDs = validUUIDs + invalidUUIDs

        let startTime = Date()
        for uuid in allUUIDs {
            _ = Validators.isValidUUIDString(uuid)
        }
        let elapsed = Date().timeIntervalSince(startTime)

        // Should validate 10,000 UUIDs in under 1 second
        #expect(elapsed < 1.0, "UUID validation too slow: \(elapsed) seconds")
    }
}
