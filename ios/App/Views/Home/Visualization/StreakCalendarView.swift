//
//  StreakCalendarView.swift
//  App
//
//  Displays a calendar view of writing streak history
//

import TeumCore
import TeumApple
import SwiftUI

struct StreakCalendarView: View {
    @EnvironmentObject var streakManager: StreakManager
    @EnvironmentObject var languageManager: LanguageManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var colorScheme

    @State private var selectedMonth = Date()
    @State private var calendarData: [Date: Int] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Streak Stats Header
                    VStack(spacing: 12) {
                        HStack(spacing: 40) {
                            VStack {
                                Text("\(streakManager.currentStreak)")
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundColor(.primary)
                                Text(NSLocalizedString("streak_current", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            VStack {
                                Text("\(streakManager.longestStreak)")
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundColor(.primary)
                                Text(NSLocalizedString("streak_longest", comment: ""))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical)

                        // Achievement badges
                        if !streakManager.streak.milestones.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(
                                        streakManager.streak.milestones.sorted { $0.key < $1.key },
                                        id: \.key
                                    ) { milestone, day in
                                        MilestoneBadge(days: milestone, achievedDate: TimeGrid.onThisDevice.date(of: day))
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))
                    .cornerRadius(12)
                    .padding(.horizontal)

                    // Month Navigation
                    HStack {
                        Button(action: previousMonth) {
                            Image(systemName: "chevron.left")
                                .font(.title2)
                                .foregroundColor(.primary)
                        }

                        Spacer()

                        Text(monthYearString(from: selectedMonth))
                            .font(.title2)
                            .fontWeight(.semibold)

                        Spacer()

                        Button(action: nextMonth) {
                            Image(systemName: "chevron.right")
                                .font(.title2)
                                .foregroundColor(.primary)
                        }
                    }
                    .padding(.horizontal, 24)

                    // Calendar Grid
                    CalendarGridView(
                        month: selectedMonth,
                        calendarData: calendarData
                    )
                    .padding(.horizontal)

                    // Legend
                    HStack(spacing: 20) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 12, height: 12)
                            Text(NSLocalizedString("streak_wrote_note", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.gray.opacity(0.3))
                                .frame(width: 12, height: 12)
                            Text(NSLocalizedString("streak_no_note", comment: ""))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle(NSLocalizedString("streak_calendar_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(NSLocalizedString("button_done", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            loadCalendarData()
        }
    }

    // MARK: - Helper Methods

    private func loadCalendarData() {
        var data: [Date: Int] = [:]
        let grid = TimeGrid.onThisDevice
        for day in grid.monthDays(containing: selectedMonth) {
            let date = grid.date(of: day)
            if streakManager.hasActivity(for: date) {
                data[date] = 1 // Simple indicator that there was activity
            }
        }

        calendarData = data
    }

    private func previousMonth() {
        let grid = TimeGrid.onThisDevice
        selectedMonth = grid.date(of: grid.firstOfMonth(-1, from: selectedMonth))
        loadCalendarData()
    }

    private func nextMonth() {
        let grid = TimeGrid.onThisDevice
        selectedMonth = grid.date(of: grid.firstOfMonth(1, from: selectedMonth))
        loadCalendarData()
    }

    private func monthYearString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = languageManager.appLocale
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }
}

// MARK: - Calendar Grid View

struct CalendarGridView: View {
    let month: Date
    let calendarData: [Date: Int]
    @EnvironmentObject var languageManager: LanguageManager

    /// Weekday letters (Sunday first in the strings file), rotated to the user's week start.
    private var daysOfWeek: [String] {
        let sundayFirst = NSLocalizedString("weekdays_short", comment: "").components(separatedBy: ",")
        let shift = TimeGrid.onThisDevice.weekStart.rawValue - 1
        return Array(sundayFirst[shift...] + sundayFirst[..<shift])
    }

    var body: some View {
        VStack(spacing: 12) {
            // Day headers
            HStack(spacing: 0) {
                ForEach(daysOfWeek, id: \.self) { day in
                    Text(day)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            // Calendar days
            let days = generateCalendarDays()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 12) {
                ForEach(days, id: \.self) { date in
                    if let date {
                        StreakDayCell(date: date, hasNote: (calendarData[date] ?? 0) > 0)
                    } else {
                        Color.clear
                            .frame(height: 40)
                    }
                }
            }
        }
    }

    /// The month as rows of 7, starting on the user's week start (TimeGrid).
    private func generateCalendarDays() -> [Date?] {
        let grid = TimeGrid.onThisDevice
        let monthDays = grid.monthDays(containing: month)
        let firstDate = grid.date(of: monthDays[0])

        var days: [Date?] = Array(repeating: nil, count: grid.weekdayIndex(of: firstDate))
        days.append(contentsOf: monthDays.map { grid.date(of: $0) })

        // Pad to complete the last week
        while !days.count.isMultiple(of: 7) {
            days.append(nil)
        }

        return days
    }
}

// MARK: - Streak Day Cell

struct StreakDayCell: View {
    let date: Date
    let hasNote: Bool

    @Environment(\.colorScheme) var colorScheme

    private var isToday: Bool {
        TimeGrid.onThisDevice.isSameDay(date, Date())
    }

    private var isFuture: Bool {
        date > Date()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(backgroundColor)
                .frame(width: 40, height: 40)

            if isToday {
                Circle()
                    .stroke(Color.blue, lineWidth: 2)
                    .frame(width: 40, height: 40)
            }

            Text("\(TimeGrid.onThisDevice.day(of: date).day)")
                .font(.system(size: 16, weight: isToday ? .bold : .regular))
                .foregroundColor(textColor)
        }
    }

    private var backgroundColor: Color {
        if hasNote {
            Color.green.opacity(colorScheme == .dark ? 0.8 : 1.0)
        } else if isFuture {
            Color.gray.opacity(0.1)
        } else {
            Color.gray.opacity(0.3)
        }
    }

    private var textColor: Color {
        if hasNote {
            .white
        } else if isFuture {
            .secondary
        } else {
            .primary
        }
    }
}

// MARK: - Milestone Badge

struct MilestoneBadge: View {
    let days: Int
    let achievedDate: Date
    @EnvironmentObject var languageManager: LanguageManager

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(badgeColor)
                    .frame(width: 60, height: 60)

                Text(badgeEmoji)
                    .font(.system(size: 28))
            }

            Text(NSLocalizedString("streak_days_format", comment: "").replacingOccurrences(of: "%d", with: "\(days)"))
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.primary)

            Text(dateString)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var badgeEmoji: String {
        switch days {
        case 7: "🌟"
        case 30: "🏆"
        case 50: "💪"
        case 100: "💯"
        case 200: "🎯"
        case 365: "👑"
        case 500: "🚀"
        case 1000: "🌈"
        default: "⭐"
        }
    }

    private var badgeColor: Color {
        switch days {
        case 7: .yellow.opacity(0.3)
        case 30: .orange.opacity(0.3)
        case 50: .purple.opacity(0.3)
        case 100: .red.opacity(0.3)
        case 200: .blue.opacity(0.3)
        case 365: .indigo.opacity(0.3)
        case 500: .pink.opacity(0.3)
        case 1000: .green.opacity(0.3)
        default: .gray.opacity(0.3)
        }
    }

    private var dateString: String {
        let formatter = DateFormatter()
        formatter.locale = languageManager.appLocale
        formatter.dateStyle = .short
        return formatter.string(from: achievedDate)
    }
}

// Preview
struct StreakCalendarView_Previews: PreviewProvider {
    static var previews: some View {
        StreakCalendarView()
    }
}
