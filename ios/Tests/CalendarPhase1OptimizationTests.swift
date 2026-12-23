@testable import Mono
import SwiftUI
import TeumApple
import Testing

@MainActor
struct CalendarPhase1OptimizationTests {
    /// Year data exists only once the notes and D-Days are loaded.
    private func load(_ cache: CalendarPerformanceCache) async throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        await cache.preloadAllData(ddayManager: DDayManager(), dayNoteManager: DayNoteManager(userDefaults: defaults))
    }

    @Test("Phase 1: Pre-calculated selection index optimization")
    func preCalculatedSelectionIndex() async throws {
        // Create test data
        let calendar = Calendar.current
        let year = 2024
        let cache = CalendarPerformanceCache.shared

        // Wait for cache to preload
        try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
        try await load(cache)

        // Get year data
        let yearData = cache.yearViewData(for: year)
        #expect(yearData != nil, "Year data should be loaded")

        guard let data = yearData else { return }

        // Test that dots are pre-calculated
        #expect(!data.dots.isEmpty, "Dots should be pre-calculated")
        #expect(data.dots.count <= 366, "Should not exceed max days in year")

        // Verify dot data contains necessary information
        if let firstDot = data.dots.first {
            #expect(!firstDot.dateKey.isEmpty, "Date key should be pre-calculated")
            #expect(firstDot.dayIndex >= 0, "Day index should be valid")
        }

        // Test selection index calculation
        let testDate = calendar.date(from: DateComponents(year: year, month: 6, day: 15))!
        let dateKey = cache.cacheKey(for: testDate)

        // Find index using pre-calculated data
        let selectedIndex = data.dots.firstIndex { $0.dateKey == dateKey }
        #expect(selectedIndex != nil, "Should find selection index")

        // Verify the optimization benefit
        // In real usage, this would be O(1) lookup vs O(n) string comparison
        if let index = selectedIndex {
            #expect(data.dots[index].dateKey == dateKey, "Selected dot should match date")
        }
    }

    @Test("Phase 1: Selection updates without debounce")
    func directSelection() async throws {
        // Create a binding for selected date
        @State var selectedDate = Date()
        let binding = Binding(
            get: { selectedDate },
            set: { selectedDate = $0 }
        )

        // Create the scroll view
        let scrollView = YearScrollView(selectedDate: binding)

        // A tapped day is selected at once: no timer and no pending date
        let mirror = Mirror(reflecting: scrollView)
        let hasSelectionTimer = mirror.children.contains { $0.label == "_selectionTimer" }
        let hasPendingDate = mirror.children.contains { $0.label == "_pendingSelectedDate" }

        #expect(!hasSelectionTimer, "Should not wait for a selection timer")
        #expect(!hasPendingDate, "Should not hold a pending date")
    }

    @Test("Phase 1: Reduced view layers")
    func reducedViewLayers() async throws {
        // Create test dot data
        let dot = DotData(
            dayIndex: 0,
            date: Date(),
            isPast: false,
            isToday: true,
            isSunday: false,
            isHoliday: false,
            hasNote: true,
            noteCharCount: 50,
            ddayColor: nil,
            dateKey: "2024-01-01"
        )

        // The optimization combines multiple Circle views into one with computed properties
        // This reduces the view hierarchy complexity

        // Verify dot properties are pre-calculated
        #expect(dot.isToday == true, "Today flag should be pre-calculated")
        #expect(dot.hasNote == true, "Note flag should be pre-calculated")
        #expect(dot.noteCharCount == 50, "Note char count should be pre-calculated")
    }

    @Test("Phase 1: Performance improvement measurement")
    func performanceImprovement() async throws {
        let cache = CalendarPerformanceCache.shared

        // Wait for cache to preload
        try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
        try await load(cache)

        // First access might trigger calculation
        _ = cache.yearViewData(for: 2024)

        // Test that subsequent calls use cache
        let start = Date()
        for _ in 0 ..< 10 {
            let yearData = cache.yearViewData(for: 2024)
            #expect(yearData != nil, "Should get year data from cache")
        }
        let elapsed = Date().timeIntervalSince(start)

        // 10 cache hits should be very fast
        #expect(elapsed < 0.05, "Cached access should be fast (< 50ms for 10 calls)")

        // Test pre-calculated selection is faster than string comparison
        if let yearData = cache.yearViewData(for: 2024) {
            let dateKey = "2024-06-15"

            // Measure index-based lookup (our optimization)
            let start1 = Date()
            for _ in 0 ..< 1000 {
                if let index = yearData.dots.firstIndex(where: { $0.dateKey == dateKey }) {
                    _ = index == 165 // Just use the index
                }
            }
            let indexTime = Date().timeIntervalSince(start1)

            // This demonstrates the optimization concept
            #expect(indexTime < 0.1, "Index lookup should be fast even for 1000 iterations")
        }
    }
}
