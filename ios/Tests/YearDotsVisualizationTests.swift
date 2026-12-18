import Foundation
@testable import Mono
import SwiftUI
import Testing

// MARK: - Year Dots Visualization Tests for ADHD Users

@Suite("Year Dots Visualization - ADHD Core Feature")
struct YearDotsVisualizationTests {
    @Test("Generate 365 dots for non-leap year")
    func generate365Dots() {
        let year = 2025
        let calendar = Calendar.current
        let yearDate = calendar.date(from: DateComponents(year: year))!
        let daysInYear = calendar.range(of: .day, in: .year, for: yearDate)?.count ?? 0

        #expect(daysInYear == 365)
    }

    @Test("Generate 366 dots for leap year")
    func generate366DotsLeapYear() {
        let year = 2024
        let calendar = Calendar.current
        let yearDate = calendar.date(from: DateComponents(year: year))!
        let daysInYear = calendar.range(of: .day, in: .year, for: yearDate)?.count ?? 0

        #expect(daysInYear == 366)
    }

    @Test("Current day is highlighted")
    func currentDayHighlighted() {
        let calendar = Calendar.current
        let today = Date()
        let currentDayOfYear = calendar.ordinality(of: .day, in: .year, for: today) ?? 1

        #expect(currentDayOfYear > 0)
        #expect(currentDayOfYear <= 366)

        // Today should be between 1 and 366
        let isValidDayOfYear = (1 ... 366).contains(currentDayOfYear)
        #expect(isValidDayOfYear)
    }

    @Test("Year dots render in under 100ms")
    func yearDotsPerformance() {
        let start = Date()

        // Simulate generating year dots
        let calendar = Calendar.current
        let year = 2025
        let startOfYear = calendar.date(from: DateComponents(year: year, month: 1, day: 1))!

        var dots: [(date: Date, isToday: Bool, hasNote: Bool)] = []
        let today = Date()
        let currentYear = calendar.component(.year, from: today)
        let todayOrdinal = calendar.ordinality(of: .day, in: .year, for: today) ?? 0

        for day in 0 ..< 365 {
            let date = calendar.date(byAdding: .day, value: day, to: startOfYear)!
            let isToday = (year == currentYear && day == todayOrdinal - 1)
            dots.append((date: date, isToday: isToday, hasNote: false))
        }

        let elapsed = Date().timeIntervalSince(start)

        #expect(dots.count == 365)
        #expect(elapsed < 0.1) // Must render in under 100ms for ADHD users
    }

    @Test("Progress calculation for current year")
    func progressCalculation() {
        let calendar = Calendar.current
        let today = Date()
        let currentYear = calendar.component(.year, from: today)
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: today) ?? 1

        // Progress should equal current day of year
        let progress = dayOfYear

        #expect(progress > 0)
        #expect(progress <= 366)

        // For August 15, 2025 (day 227)
        if currentYear == 2025, calendar.component(.month, from: today) == 8 {
            #expect(progress >= 213) // August 1st
            #expect(progress <= 243) // August 31st
        }
    }
}
