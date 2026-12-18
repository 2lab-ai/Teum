//
//  CalendarPerformanceCache.swift
//  App
//
//  Performance optimized calendar cache manager

import TeumCore
import TeumApple
import Foundation
import SwiftUI
#if !EXTENSION
#endif
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Calendar Performance Cache

@MainActor
class CalendarPerformanceCache: ObservableObject {
    static let shared = CalendarPerformanceCache()

    // MARK: - Properties

    private var noteCache: [String: Bool] = [:]
    private var ddayColorCache: [String: Color] = [:]
    private var notesCache: [String: [DayNote]] = [:]
    private var yearDataCache: [Int: YearData] = [:]
    private var lastRefresh = Date()

    private var allNotesCache: [DayNote] = []
    private var allDDaysCache: [DDay] = []
    private var notesByDateCache: [String: [DayNote]] = [:]
    private var isPreloading = false
    private var isDataLoaded = false

    private var yearViewCache: [Int: YearViewData] = [:]
    private var todayDateKey: String = ""
    private var todayYear: Int = 0

    /// Days and years come from TimeGrid (gregorian, this device's time zone, the user's week start),
    /// never from the device calendar — `.prd/01-spec.md` §2-1.
    private var grid: TimeGrid { .onThisDevice }
    private var invalidationTimer: Timer?

    // MARK: - Initialization

    private init() {
        updateTodayInfo()
        setupNotifications()
        scheduleNextDayUpdate()
    }

    // MARK: - Setup

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDataChange),
            name: .dayNoteDataChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDataChange),
            name: .ddayDataChanged,
            object: nil
        )

        #if canImport(UIKit)
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleMemoryWarning),
                name: UIApplication.didReceiveMemoryWarningNotification,
                object: nil
            )
        #endif
    }

    private func updateTodayInfo() {
        let today = Date()
        todayDateKey = cacheKey(for: today)
        todayYear = grid.day(of: today).year
    }

    private func scheduleNextDayUpdate() {
        let timeUntilMidnight = grid.dayInterval(containing: Date()).end.timeIntervalSinceNow

        DispatchQueue.main.asyncAfter(deadline: .now() + timeUntilMidnight) { [weak self] in
            self?.updateTodayCache()
            self?.scheduleNextDayUpdate()
        }
    }

    private func updateTodayCache() {
        updateTodayInfo()
        yearViewCache.removeAll()
        objectWillChange.send()
    }

    // MARK: - Event Handlers

    @objc private func handleDataChange() {
        invalidate()
    }

    @objc private func handleMemoryWarning() {
        yearViewCache.removeAll()
        clearDistantCache(currentYear: todayYear, keepRange: 0)
        objectWillChange.send()
    }

    // MARK: - Data Loading

    #if !EXTENSION
        func preloadAllData(ddayManager: DDayManager, dayNoteManager: DayNoteManager) async {
            guard !isPreloading else { return }
            isPreloading = true

            await withTaskGroup(of: Void.self) { group in
                // Load notes
                group.addTask { [weak self] in
                    await self?.loadNotes(from: dayNoteManager)
                }

                // Load D-Days
                group.addTask { [weak self] in
                    await self?.loadDDays(from: ddayManager)
                }
            }

            isDataLoaded = true
            isPreloading = false
            yearViewCache.removeAll()

            await MainActor.run { [weak self] in
                self?.objectWillChange.send()
            }
        }

        private func loadNotes(from manager: DayNoteManager) async {
            let notes = await MainActor.run {
                manager.loadNotes()
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                allNotesCache = notes

                notesByDateCache.removeAll()
                for note in notes where note.isVisible {
                    let key = cacheKey(for: note.date)
                    if notesByDateCache[key] == nil {
                        notesByDateCache[key] = []
                    }
                    notesByDateCache[key]?.append(note)
                    noteCache[key] = true
                }
            }
        }

        private func loadDDays(from manager: DDayManager) async {
            let ddays = await MainActor.run {
                manager.ddays
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                allDDaysCache = ddays

                ddayColorCache.removeAll()
                for dday in ddays {
                    let key = cacheKey(for: dday.date)
                    if let color = dday.color {
                        ddayColorCache[key] = Color(color)
                    }
                }
            }
        }
    #endif

    // MARK: - Cache Management

    /// `YYYY-MM-DD` of `date`'s day in the TimeGrid.
    func cacheKey(for date: Date) -> String {
        grid.day(of: date).text
    }

    func invalidate() {
        invalidationTimer?.invalidate()
        invalidationTimer = Timer.scheduledTimer(
            withTimeInterval: 0.3,
            repeats: false
        ) { [weak self] _ in
            Task { @MainActor in
                self?.performInvalidation()
            }
        }
    }

    private func performInvalidation() {
        noteCache.removeAll()
        ddayColorCache.removeAll()
        notesCache.removeAll()
        yearDataCache.removeAll()
        notesByDateCache.removeAll()
        yearViewCache.removeAll()
        lastRefresh = Date()
        isDataLoaded = false

        DispatchQueue.main.async { [weak self] in
            self?.objectWillChange.send()
        }
    }

    // MARK: - Year View Data

    func yearViewData(for year: Int) -> YearViewData? {
        if let cached = yearViewCache[year] {
            return cached
        }

        if isDataLoaded {
            let data = calculateYearViewData(for: year)
            yearViewCache[year] = data
            return data
        }

        return nil
    }

    private func calculateYearViewData(for year: Int) -> YearViewData? {
        let totalDays = TimeGrid.daysInYear(year)
        let progress = calculateProgress(for: year, totalDays: totalDays)
        let dots = calculateDots(for: year)

        return YearViewData(
            year: year,
            progress: progress,
            totalDays: totalDays,
            dots: dots
        )
    }

    private func calculateProgress(for year: Int, totalDays: Int) -> Int {
        if year < todayYear {
            return 100
        } else if year > todayYear {
            return 0
        } else {
            // Same as the year widget: days already over / days in the year.
            return Int((Double(grid.yearProgress(at: Date()).elapsedDays) / Double(totalDays)) * 100)
        }
    }

    private func calculateDots(for year: Int) -> [DotData] {
        let grid = grid
        let today = grid.day(of: Date())
        let days = grid.yearDays(year)
        var dots: [DotData] = []
        dots.reserveCapacity(days.count)

        for (dayIndex, day) in days.enumerated() {
            let date = grid.date(of: day)
            let dateKey = day.text
            let isPast = day < today
            let isToday = day == today
            let isSunday = grid.weekday(of: day) == 1
            let isHoliday = false // Future: HolidayService integration

            let notes = notesByDateCache[dateKey] ?? []
            let hasNote = !notes.isEmpty // only visible notes are cached (DayNote.isVisible)
            let totalChars = notes.reduce(0) { $0 + $1.charCount }
            let ddayColor = ddayColorCache[dateKey]

            let dot = DotData(
                dayIndex: dayIndex,
                date: date,
                isPast: isPast,
                isToday: isToday,
                isSunday: isSunday,
                isHoliday: isHoliday,
                hasNote: hasNote,
                noteCharCount: totalChars,
                ddayColor: ddayColor,
                dateKey: dateKey
            )
            dots.append(dot)
        }

        return dots
    }

    // MARK: - Preloading

    func preloadYear(_ year: Int) {
        _ = yearViewData(for: year)
    }

    func preloadYears(_ years: [Int]) async {
        for year in years {
            _ = yearViewData(for: year)
        }
    }

    func unloadYear(_ year: Int) {
        yearViewCache.removeValue(forKey: year)
    }

    func clearDistantCache(currentYear: Int, keepRange: Int = 3) {
        let minYear = currentYear - keepRange
        let maxYear = currentYear + keepRange

        yearViewCache = yearViewCache.filter { year, _ in
            year >= minYear && year <= maxYear
        }
    }
}
