@testable import TeumCore
import Foundation
import Testing

@Suite("NoteIntensity Tests")
struct NoteIntensityTests {
    @Test("NoteIntensity raw values")
    func noteIntensityRawValues() {
        #expect(NoteIntensity.empty.rawValue == 0)
        #expect(NoteIntensity.light.rawValue == 1)
        #expect(NoteIntensity.medium.rawValue == 2)
        #expect(NoteIntensity.dark.rawValue == 3)
    }

    @Test("NoteIntensity Codable")
    func noteIntensityCodable() throws {
        let intensities: [NoteIntensity] = [.empty, .light, .medium, .dark]

        for intensity in intensities {
            let encoder = JSONEncoder()
            let data = try encoder.encode(intensity)

            let decoder = JSONDecoder()
            let decodedIntensity = try decoder.decode(NoteIntensity.self, from: data)

            #expect(decodedIntensity == intensity)
        }
    }

    @Test("noteIntensity function for empty")
    func noteIntensityForEmpty() {
        #expect(NoteIntensity(charCount: 0) == .empty)
    }

    @Test("noteIntensity function for light")
    func noteIntensityForLight() {
        #expect(NoteIntensity(charCount: 1) == .light)
        #expect(NoteIntensity(charCount: 25) == .light)
        #expect(NoteIntensity(charCount: 50) == .light)
    }

    @Test("noteIntensity function for medium")
    func noteIntensityForMedium() {
        #expect(NoteIntensity(charCount: 51) == .medium)
        #expect(NoteIntensity(charCount: 100) == .medium)
        #expect(NoteIntensity(charCount: 150) == .medium)
    }

    @Test("noteIntensity function for dark")
    func noteIntensityForDark() {
        #expect(NoteIntensity(charCount: 151) == .dark)
        #expect(NoteIntensity(charCount: 200) == .dark)
        #expect(NoteIntensity(charCount: 500) == .dark)
        #expect(NoteIntensity(charCount: 1000) == .dark)
    }

    @Test("noteIntensity boundary values")
    func noteIntensityBoundaryValues() {
        // Test exact boundaries
        #expect(NoteIntensity(charCount: 0) == .empty)
        #expect(NoteIntensity(charCount: 1) == .light)
        #expect(NoteIntensity(charCount: 50) == .light)
        #expect(NoteIntensity(charCount: 51) == .medium)
        #expect(NoteIntensity(charCount: 150) == .medium)
        #expect(NoteIntensity(charCount: 151) == .dark)
    }
}
