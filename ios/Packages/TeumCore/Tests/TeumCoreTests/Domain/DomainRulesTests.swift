import Foundation
@testable import TeumCore
import Testing

struct DomainRulesTests {
    @Test func noteValidationRules() {
        // validate length
        #expect(NoteValidationRules.validateNoteText(String(repeating: "a", count: 10)) == .success)
        let tooLong = String(repeating: "a", count: NoteValidationRules.maxCharacterCount + 1)
        #expect(NoteValidationRules.validateNoteText(tooLong) == .failure(.exceedsMaxLength))
    }
}
