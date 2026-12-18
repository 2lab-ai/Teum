import Foundation
import Testing
@testable import TeumCore

struct RestoreBatchTests {
    @Test func partialAndEmptyCannotReplace() throws {
        let note = DayNote(text: "one")
        let path = "notes/2026/03/\(note.id.uuidString.lowercased()).enc"
        var batch = RestoreBatch(fileCount: 2)
        try batch.append([note], from: path)
        #expect(throws: RestoreBatch.Failure.incomplete) { try batch.validated() }
        #expect(throws: RestoreBatch.Failure.duplicate) { try batch.append([note], from: path) }
        #expect(throws: RestoreBatch.Failure.incomplete) { try RestoreBatch(fileCount: 0).validated() }
    }

    @Test func identityMustMatchTheFile() throws {
        let note = DayNote(text: "한글")
        let path = "notes/2026/03/\(note.id).enc"
        var batch = RestoreBatch(fileCount: 1)
        #expect(throws: RestoreBatch.Failure.malformedFile) { try batch.append([], from: path) }
        #expect(throws: RestoreBatch.Failure.malformedFile) { try batch.append([note, note], from: path) }
        #expect(throws: RestoreBatch.Failure.malformedFile) { try batch.append([DayNote(text: "wrong")], from: path) }
        try batch.append([note], from: path)
        #expect(try batch.validated() == [note])
    }
}
