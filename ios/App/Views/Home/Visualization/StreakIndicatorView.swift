//
//  StreakIndicatorView.swift
//  App
//
//  Displays the current writing streak
//

#if !EXTENSION
    import TeumCore
    import SwiftUI

    struct StreakIndicatorView: View {
        let streakData: Streak
        @State private var showingCalendar = false

        var body: some View {
            VStack(alignment: .trailing, spacing: 4) {
                // Streak count with flame
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 18))

                    Text("\(streakData.currentStreak)")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.primary)
                }

                // Streak label
                Text("streak_current")
                    .font(.caption)
                    .foregroundColor(.secondary)

                // Progress to next milestone
                if let nextMilestone = streakData.nextMilestone {
                    ProgressView(value: streakData.progressToNextMilestone)
                        .progressViewStyle(LinearProgressViewStyle())
                        .tint(Color.primary)
                        .scaleEffect(x: 1, y: 0.6, anchor: .center)
                        .frame(width: 50)

                    Text(String(format: NSLocalizedString("streak_days_format", comment: ""), nextMilestone))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(12)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)
            .onTapGesture {
                // Show detailed streak view
                showStreakDetails()
            }
            .sheet(isPresented: $showingCalendar) {
                StreakCalendarView()
            }
        }

        private func showStreakDetails() {
            // Haptic feedback
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()

            // Show detailed streak calendar view
            showingCalendar = true
        }
    }

    // Preview
    struct StreakIndicatorView_Previews: PreviewProvider {
        static var previews: some View {
            VStack {
                ForEach([7, 100, 365], id: \.self) { days in
                    StreakIndicatorView(streakData: Streak(
                        notes: (0 ..< days).map { DayNote(date: Date().addingTimeInterval(-Double($0) * 86400), text: "x") },
                        today: Date(),
                        grid: TimeGrid(timeZone: .current, weekStart: .monday)
                    ))
                }
            }
            .padding()
        }
    }
#endif
