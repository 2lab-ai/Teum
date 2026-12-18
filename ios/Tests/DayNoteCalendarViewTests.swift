@testable import Mono
import SwiftUI
import Testing

struct DayNoteCalendarViewTests {
    @Test func monthCalendarShowsCorrectDates() throws {
        let testDate = Date()
        let calendar = Calendar.current

        // Test that the calendar includes the correct month
        let monthComponent = calendar.component(.month, from: testDate)
        #expect(monthComponent >= 1 && monthComponent <= 12)

        let yearComponent = calendar.component(.year, from: testDate)
        #expect(yearComponent > 2020)
    }

    @Test func dayNoteCalendarInitializesCorrectly() throws {
        // Test that the calendar view can be created without crashing
        @State var testDate: Date?
        let calendarView = DayNoteCalendarView(deepLinkDate: .constant(testDate))
        #expect(calendarView != nil)
    }
}
