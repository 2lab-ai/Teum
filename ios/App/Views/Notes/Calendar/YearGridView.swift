//
//  YearGridView.swift
//  App
//
//  Year grid view component extracted from YearScrollView
//

import TeumApple
import TeumCore
#if !EXTENSION
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

#if !EXTENSION
    struct YearGridView: View {
        var year: Int
        @Binding var selectedDate: Date
        @ObservedObject var cacheManager: CalendarPerformanceCache
        var onDateSelected: (Date) -> Void // Phase 1: Callback for debounced selection
        @State private var yearData: YearViewData?
        @State private var selectedDateKey: String = ""
        @State private var selectedDotIndex: Int? // Phase 1: Pre-calculated selection index

        private let columns = 21
        private let rows = 18
        private let spacing: CGFloat = 6
        private let calendar = Calendar.current

        // Shared date formatter to avoid creating new ones
        private let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale.current
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()

        var body: some View {
            let dotSize: CGFloat = 10
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(String(format: NSLocalizedString("widget.year.title", comment: ""), year))
                        .font(.system(size: 20, weight: .bold))
                    Spacer()
                    if let data = yearData {
                        Text("\(data.progress)%")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }

                if let data = yearData {
                    // Use pre-calculated data
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(dotSize), spacing: spacing), count: columns),
                        spacing: spacing
                    ) {
                        ForEach(0 ..< min(data.totalDays, columns * rows), id: \.self) { idx in
                            if idx < data.dots.count {
                                dayDot(data.dots[idx], index: idx, dotSize: dotSize)
                                    .drawingGroup() // Flatten view hierarchy for better performance
                            }
                        }

                        // Fill remaining spots with clear circles
                        if data.totalDays < columns * rows {
                            ForEach(data.totalDays ..< (columns * rows), id: \.self) { _ in
                                Circle()
                                    .frame(width: dotSize, height: dotSize)
                                    .foregroundColor(.clear)
                            }
                        }
                    }
                } else {
                    // Loading placeholder
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(dotSize), spacing: spacing), count: columns),
                        spacing: spacing
                    ) {
                        ForEach(0 ..< (columns * rows), id: \.self) { _ in
                            Circle()
                                .frame(width: dotSize, height: dotSize)
                                .foregroundColor(.gray.opacity(0.1))
                        }
                    }
                }
            }
            .onAppear {
                // Load data asynchronously to avoid blocking
                Task { @MainActor in
                    yearData = cacheManager.yearViewData(for: year)
                    selectedDateKey = dateFormatter.string(from: selectedDate)
                    updateSelectedIndex()
                }
            }
            .onReceive(cacheManager.objectWillChange) { _ in
                // Update only if this year's data is likely cached
                yearData = cacheManager.yearViewData(for: year)
                updateSelectedIndex()
            }
            .onChange(of: selectedDate) { _, newValue in
                selectedDateKey = dateFormatter.string(from: newValue)
                updateSelectedIndex()
            }
        }

        @ViewBuilder
        private func dayDot(_ dot: DotData, index: Int, dotSize: CGFloat) -> some View {
            // Phase 1: Use pre-calculated index for O(1) selection check
            let isSelected = index == selectedDotIndex

            // Single circle with computed modifiers (Phase 1 optimization)
            Circle()
                .fill(dotColor(dot))
                .frame(width: dotSize, height: dotSize)
                .overlay(
                    // Combine all rings into one overlay
                    Circle()
                        .strokeBorder(
                            computedRingColor(dot: dot, isSelected: isSelected),
                            lineWidth: computedRingWidth(dot: dot, isSelected: isSelected)
                        )
                        .frame(
                            width: dotSize + (isSelected ? 7 : shouldExpandRing(dot: dot, isSelected: isSelected) ? 4 : 0),
                            height: dotSize + (isSelected ? 7 : shouldExpandRing(dot: dot, isSelected: isSelected) ? 4 : 0)
                        )
                        .opacity(shouldShowRing(dot: dot, isSelected: isSelected) ? 1 : 0)
                )
                .onTapGesture {
                    // Phase 1: Debounced selection update
                    handleDotSelection(dot.date)
                }
        }

        private func dotColor(_ dot: DotData) -> Color {
            if dot.isToday { return .primary }
            if dot.hasNote { return noteRingColor(dot.noteCharCount) }
            return Color.primary.opacity(dot.isPast ? 0.27 : 0.09)
        }

        private func noteRingColor(_ charCount: Int) -> Color {
            switch NoteIntensity(charCount: charCount) {
            case .empty: Color.primary.opacity(0.60)
            case .light: Color.primary.opacity(0.55)
            case .medium: Color.primary.opacity(0.78)
            case .dark: Color.primary
            }
        }

        // Phase 1 optimization helpers
        private func computedRingColor(dot: DotData, isSelected: Bool) -> Color {
            if isSelected {
                return .primary
            } else if dot.ddayColor != nil {
                return .secondary
            } else if dot.isToday {
                return .primary
            } else if dot.hasNote {
                return noteRingColor(dot.noteCharCount)
            }
            return .clear
        }

        private func computedRingWidth(dot: DotData, isSelected: Bool) -> CGFloat {
            if isSelected || dot.ddayColor != nil || dot.hasNote || dot.isToday {
                return 2
            }
            return 0
        }

        private func shouldExpandRing(dot: DotData, isSelected: Bool) -> Bool {
            isSelected || dot.ddayColor != nil || dot.isToday
        }

        private func shouldShowRing(dot: DotData, isSelected: Bool) -> Bool {
            isSelected || dot.ddayColor != nil || dot.hasNote || dot.isToday
        }

        // Phase 1: Update selected index when date changes
        private func updateSelectedIndex() {
            guard let data = yearData else {
                selectedDotIndex = nil
                return
            }

            // Use binary search if dots are sorted by date, otherwise linear search
            selectedDotIndex = data.dots.firstIndex { $0.dateKey == selectedDateKey }
        }

        // Phase 1: Handle dot selection with debounce
        private func handleDotSelection(_ date: Date) {
            onDateSelected(date)
        }
    }
#endif
