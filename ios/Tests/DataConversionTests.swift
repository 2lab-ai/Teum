//
//  DataConversionTests.swift
//  MonoTests
//
//  Tests for Data(string.utf8) conversion changes
//

@testable import Mono
import XCTest

final class DataConversionTests: XCTestCase {
    // MARK: - Data Conversion Tests

    func testDataFromUTF8_withStandardString_convertsCorrectly() {
        let testString = "Hello, World!"
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)
        XCTAssertEqual(data.count, testString.count)

        // Verify it can be converted back
        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    func testDataFromUTF8_withEmoji_convertsCorrectly() {
        let testString = "Hello 👋 World 🌍"
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)
        // Emoji take more bytes in UTF-8
        XCTAssertGreaterThan(data.count, testString.count)

        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    func testDataFromUTF8_withMultilineString_convertsCorrectly() {
        let testString = """
        Line 1
        Line 2
        Line 3
        """
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)

        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    func testDataFromUTF8_withSpecialCharacters_convertsCorrectly() {
        let testString = "Special: !@#$%^&*()_+-=[]{}|;':\",./<>?"
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)

        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    func testDataFromUTF8_withEmptyString_producesEmptyData() {
        let testString = ""
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)
        XCTAssertEqual(data.count, 0)

        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    func testDataFromUTF8_withUnicodeCharacters_convertsCorrectly() {
        let testString = "Unicode: 你好世界 مرحبا بالعالم"
        let data = Data(testString.utf8)

        XCTAssertNotNil(data)

        let convertedBack = String(data: data, encoding: .utf8)
        XCTAssertEqual(convertedBack, testString)
    }

    // MARK: - Base64 Encoding Tests

    func testBase64Encoding_withDataFromUTF8_encodesCorrectly() {
        let testString = "Hello, Base64!"
        let data = Data(testString.utf8)
        let base64 = data.base64EncodedString()

        XCTAssertNotNil(base64)
        XCTAssertFalse(base64.isEmpty)

        // Decode and verify
        if let decodedData = Data(base64Encoded: base64) {
            let decodedString = String(data: decodedData, encoding: .utf8)
            XCTAssertEqual(decodedString, testString)
        } else {
            XCTFail("Failed to decode base64")
        }
    }

    func testBase64Encoding_withNewlines_handlesCorrectly() {
        let testString = "Multi\nLine\nString"
        let data = Data(testString.utf8)
        let base64 = data.base64EncodedString()

        // Remove newlines from base64 (as done in GitHub sync)
        let cleanBase64 = base64.replacingOccurrences(of: "\n", with: "")

        if let decodedData = Data(base64Encoded: cleanBase64) {
            let decodedString = String(data: decodedData, encoding: .utf8)
            XCTAssertEqual(decodedString, testString)
        } else {
            XCTFail("Failed to decode cleaned base64")
        }
    }

    // MARK: - Performance Tests

    func testDataConversionPerformance_largeString() {
        let largeString = String(repeating: "a", count: 100_000)

        measure {
            _ = Data(largeString.utf8)
        }
    }

    func testDataConversionPerformance_comparedToDataUsingEncoding() {
        let testString = String(repeating: "Test String ", count: 1000)

        // Measure new method
        let newMethodTime = measure {
            _ = Data(testString.utf8)
        }

        // Measure old method
        let oldMethodTime = measure {
            _ = testString.data(using: .utf8)
        }

        // Both should be similar in performance
        print("New method (Data.init): \(newMethodTime)")
        print("Old method (data(using:)): \(oldMethodTime)")
    }

    // MARK: - Keychain Simulation Tests

    func testKeychainDataStorage_simulation() {
        let secretValue = UUID().uuidString
        let data = Data(secretValue.utf8)

        // Simulate storing in keychain (would be actual keychain in real code)
        var storedData: Data? = data

        XCTAssertNotNil(storedData)

        // Simulate retrieving from keychain
        if let retrievedData = storedData,
           let retrievedString = String(data: retrievedData, encoding: .utf8)
        {
            XCTAssertEqual(retrievedString, secretValue)
        } else {
            XCTFail("Failed to retrieve string from data")
        }
    }

    func testKeychainDataStorage_withComplexJSON() {
        let jsonString = """
        {
            "token": "abc123",
            "expires": 1234567890,
            "user": {
                "id": "user123",
                "name": "Test User"
            }
        }
        """

        let data = Data(jsonString.utf8)

        XCTAssertNotNil(data)

        // Verify JSON can be parsed
        do {
            let json = try JSONSerialization.jsonObject(with: data, options: [])
            XCTAssertNotNil(json)
        } catch {
            XCTFail("Failed to parse JSON: \(error)")
        }
    }
}
