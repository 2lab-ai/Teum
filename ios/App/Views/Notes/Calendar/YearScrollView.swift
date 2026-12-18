import TeumApple
import TeumCore
#if !EXTENSION
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

// Import the calendar components from Calendar folder
// (DotData, YearViewData, YearData, and CalendarPerformanceCache are now imported from
// CalendarModels.swift and CalendarPerformanceCache.swift)

#if !EXTENSION
    struct YearScrollView: View {
        @Binding var selectedDate: Date
        @EnvironmentObject var dayNoteManager: DayNoteManager
        @EnvironmentObject var ddayManager: DDayManager
        @ObservedObject private var cacheManager = CalendarPerformanceCache.shared

        // Task A & C: Single source of truth for scroll position
        @State private var focusedYear: Int?

        // Task B: User interaction tracking
        @State private var isUserInteracting = false
        @State private var pendingScrollTarget: Int?

        // Task D: Fixed year range
        private let yearRange: ClosedRange<Int>
        private let years: [Int]

        private let calendar = Calendar.current

        init(selectedDate: Binding<Date>) {
            _selectedDate = selectedDate
            let currentYear = Calendar.current.component(.year, from: Date())
            // Task D: Fixed range from 20 years ago to 20 years in future
            yearRange = (currentYear - 20) ... (currentYear + 20)
            years = Array(yearRange)
        }

        var body: some View {
            ScrollView {
                LazyVStack(spacing: 32, pinnedViews: []) {
                    ForEach(years, id: \.self) { year in
                        YearGridView(
                            year: year,
                            selectedDate: $selectedDate,
                            cacheManager: cacheManager,
                            onDateSelected: handleDateSelection
                        )
                        .id(year)
                        .onAppear {
                            handleYearAppear(year)
                        }
                    }
                }
                // Task A: Use iOS 17+ scroll position API
                .scrollTargetLayout()
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            // Task A: Modern scroll position binding
            .scrollPosition(id: $focusedYear)
            // Task A: Enable scroll snapping to year boundaries
            .scrollTargetBehavior(.viewAligned)
            // Task B: Track user interaction
            .onScrollPhaseChange { oldPhase, newPhase in
                handleScrollPhaseChange(oldPhase: oldPhase, newPhase: newPhase)
            }
            .onAppear {
                setupInitialState()
            }
            .onChange(of: selectedDate) { _, newValue in
                handleSelectedDateChange(newValue)
            }
            .onReceive(NotificationCenter.default.publisher(for: .dayNoteDataChanged)) { _ in
                refreshCache()
            }
            .onReceive(NotificationCenter.default.publisher(for: .ddayDataChanged)) { _ in
                refreshCache()
            }
        }

        // MARK: - Setup

        private func setupInitialState() {
            let initialYear = calendar.component(.year, from: selectedDate)
            focusedYear = initialYear

            // Task F: Smart preloading on startup
            Task {
                await cacheManager.preloadAllData(
                    ddayManager: ddayManager,
                    dayNoteManager: dayNoteManager
                )
                preloadAdjacentYears(around: initialYear)
            }
        }

        // MARK: - Task B: User Interaction Tracking

        private func handleScrollPhaseChange(oldPhase _: ScrollPhase, newPhase: ScrollPhase) {
            switch newPhase {
            case .idle:
                // User stopped interacting
                isUserInteracting = false
                // Apply any pending scroll if needed
                if let target = pendingScrollTarget {
                    pendingScrollTarget = nil
                    withAnimation(.easeInOut(duration: 0.3)) {
                        focusedYear = target
                    }
                }
            case .tracking, .interacting, .decelerating:
                // User is actively scrolling
                isUserInteracting = true
            case .animating:
                // Programmatic scroll animation
                break
            @unknown default:
                break
            }
        }

        // MARK: - Task C & E: Selection Handling

        private func handleDateSelection(_ date: Date) {
            // Task E: Direct update without debounce
            selectedDate = date
        }

        private func handleSelectedDateChange(_ newDate: Date) {
            let newYear = calendar.component(.year, from: newDate)

            // Task B: Only scroll if not during user interaction
            if !isUserInteracting {
                // Check if year is different from current focus
                if let currentFocus = focusedYear, currentFocus != newYear {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        focusedYear = newYear
                    }
                }
            } else {
                // Queue for after interaction ends
                pendingScrollTarget = newYear
            }
        }

        // MARK: - Task F: Smart Preloading

        private func handleYearAppear(_ year: Int) {
            // Update focused year if scroll position binding hasn't caught up
            if focusedYear == nil {
                focusedYear = year
            }

            // Task F: Preload adjacent years
            preloadAdjacentYears(around: year)
        }

        private func preloadAdjacentYears(around year: Int) {
            // Preload current year and ±1 year
            cacheManager.preloadYear(year)
            if years.contains(year - 1) {
                cacheManager.preloadYear(year - 1)
            }
            if years.contains(year + 1) {
                cacheManager.preloadYear(year + 1)
            }

            // Task F: Clear distant caches
            Task {
                await clearDistantCaches(currentYear: year)
            }
        }

        private func clearDistantCaches(currentYear: Int) async {
            // Keep cache for ±2 years only
            let keepRange = 2
            cacheManager.clearDistantCache(currentYear: currentYear, keepRange: keepRange)
        }

        // MARK: - Cache Management

        private func refreshCache() {
            cacheManager.invalidate()
            Task {
                await cacheManager.preloadAllData(
                    ddayManager: ddayManager,
                    dayNoteManager: dayNoteManager
                )
                if let focused = focusedYear {
                    preloadAdjacentYears(around: focused)
                }
            }
        }
    }

    // YearGridView moved to separate file: YearGridView.swift

    extension Date {
        func startOfDay() -> Date {
            Calendar.current.startOfDay(for: self)
        }
    }
#endif
