//
//  CalendarModels.swift
//  App
//
//  Calendar data models and structures

import TeumCore
import Foundation
import SwiftUI

// MARK: - Dot Data Model

struct DotData {
    let dayIndex: Int
    let date: Date
    let isPast: Bool
    let isToday: Bool
    let isSunday: Bool
    let isHoliday: Bool
    let hasNote: Bool
    let noteCharCount: Int
    let ddayColor: Color?
    let dateKey: String
}

// MARK: - Year View Data

struct YearViewData {
    let year: Int
    let progress: Int
    let totalDays: Int
    let dots: [DotData]
}

// MARK: - Year Data Structure

struct YearData {
    let year: Int
    let notes: [DayNote]
    let ddays: [DDay]
}

// MARK: - Calendar Constants

enum CalendarConstants {
    static let columns = 21
    static let rows = 18
    static let spacing: CGFloat = 6
    static let dotSize: CGFloat = 10
    static let yearLoadRange = 5
    static let minimumYearsLoaded = 7
    static let debounceInterval: TimeInterval = 0.05
    static let scrollDebounceInterval: TimeInterval = 0.3
}
