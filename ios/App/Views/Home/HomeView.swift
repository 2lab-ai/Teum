import SwiftUI
import TeumApple
import TeumCore

struct HomeView: View {
    @EnvironmentObject private var notes: DayNoteManager
    @EnvironmentObject private var streaks: StreakManager
    @EnvironmentObject private var dates: DDayManager
    @Environment(\.scenePhase) private var scene
    @State private var now = Date()
    @State private var showTutorial = false
    @State private var showWidgetSetupGuide = false
    @State private var showStreak = false
    @State private var addDate = false

    var body: some View {
        let grid = TimeGrid.onThisDevice
        let today = grid.day(of: now)
        let voice = Streak(notes: notes.notes.filter(\.hasAudioRecording), today: now, grid: grid)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    YearDots(now: now, grid: grid, active: streaks.streak.activeDays, dates: dates.ddays)
                    Divider()
                    dateRow(grid)
                    Divider()
                    Button { showStreak = true } label: {
                        HStack {
                            Text(String(format: NSLocalizedString("home.streak", comment: ""), streaks.currentStreak))
                            Spacer()
                            Image(systemName: "calendar").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .font(.headline)
                    recordingPrompt(voice, today: today)
                    HStack {
                        Button(NSLocalizedString("home_start_tutorial", comment: "")) { showTutorial = true }
                        Spacer()
                        Button(NSLocalizedString("home_how_to_add_widgets", comment: "")) { showWidgetSetupGuide = true }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
                }
                .frame(maxWidth: 560)
                .padding(22)
                .frame(maxWidth: .infinity)
            }
            .background(Color("backgroundPrimary"))
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear(perform: refresh)
        .onChange(of: scene) { _, next in if next == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refresh() }
        .sheet(isPresented: $showTutorial) { OnboardingTutorialView(isReviewing: true) }
        .sheet(isPresented: $showWidgetSetupGuide) { WidgetSetupGuideView() }
        .sheet(isPresented: $showStreak) { StreakCalendarView() }
        .sheet(isPresented: $addDate) {
            DDayDetailView(dday: nil, onSave: { dates.add($0) })
        }
    }

    private func refresh() {
        now = Date()
        streaks.refresh()
    }

    @ViewBuilder
    private func dateRow(_ grid: TimeGrid) -> some View {
        let sorted = dates.ddays.sorted { $0.date < $1.date }
        if let date = sorted.first(where: { $0.daysRemaining(from: now, grid: grid) >= 0 }) ?? sorted.last {
            Link(destination: DeepLink.dday(date.id).url) {
                HStack {
                    Image(systemName: "flag.fill").foregroundStyle(.orange)
                    Text(date.title).lineLimit(2)
                    Spacer()
                    Text(DDay.label(daysRemaining: date.daysRemaining(from: now, grid: grid)))
                        .bold().monospacedDigit()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .frame(minHeight: 36)
                .contentShape(Rectangle())
            }
        } else {
            Button { addDate = true } label: {
                Label(NSLocalizedString("dday_create_button", comment: ""), systemImage: "plus.circle")
                    .frame(minHeight: 36)
            }
        }
    }

    private func recordingPrompt(_ voice: Streak, today: CalendarDate) -> some View {
        let recorded = voice.activeDays.contains(today)
        let prompt = recorded ? "home.voice.done" : voice.currentStreak > 0 ? "home.voice.keep" : "home.voice.first"
        return Link(destination: DeepLink.voiceNote.url) {
            HStack(spacing: 14) {
                Image(systemName: recorded ? "waveform.circle.fill" : "mic.circle.fill")
                    .font(.largeTitle)
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: NSLocalizedString("home.voice.streak", comment: ""), voice.currentStreak))
                        .font(.headline)
                    Text(NSLocalizedString(prompt, comment: ""))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }
            .foregroundStyle(.primary)
            .padding(16)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityIdentifier("home.record")
    }
}

private struct YearDots: View {
    let now: Date
    let grid: TimeGrid
    let active: Set<CalendarDate>
    let dates: [DDay]

    var body: some View {
        let year = grid.yearProgress(at: now)
        let today = grid.day(of: now)
        let logged = Set(active.filter { $0.year == year.year && $0 <= today }.map { grid.dayOfYear(grid.date(of: $0)) - 1 })
        let markers = Set(dates.filter { grid.day(of: $0.date).year == year.year }.map { grid.dayOfYear($0.date) - 1 })
        let remaining = year.totalDays - year.elapsedDays - 1
        let columns = 24
        let rows = (year.totalDays + columns - 1) / columns
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .lastTextBaseline) {
                Text(String(year.year)).font(.system(size: 38, weight: .bold, design: .rounded))
                Spacer()
                Text(String(format: NSLocalizedString("home.remaining", comment: ""), remaining))
                    .font(.headline).monospacedDigit()
            }
            Canvas { context, size in
                let step = size.width / CGFloat(columns)
                for index in 0 ..< year.totalDays {
                    let cell = CGRect(x: CGFloat(index % columns) * step, y: CGFloat(index / columns) * step,
                                      width: step, height: step)
                    let dot = Path(ellipseIn: cell.insetBy(dx: step * 0.21, dy: step * 0.21))
                    let shade: Color = logged.contains(index) ? .green : .primary.opacity(index < year.elapsedDays ? 0.5 : 0.12)
                    context.fill(dot, with: .color(shade))
                    if index == year.elapsedDays || markers.contains(index) {
                        let ring = Path(ellipseIn: cell.insetBy(dx: step * 0.065, dy: step * 0.065))
                        context.stroke(ring, with: .color(markers.contains(index) ? .orange : .primary), lineWidth: 1.4)
                    }
                    if index == year.elapsedDays {
                        context.fill(Path(ellipseIn: cell.insetBy(dx: step * 0.38, dy: step * 0.38)), with: .color(.primary))
                    }
                }
            }
            .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
            .accessibilityHidden(true)
            HStack {
                Label(String(format: NSLocalizedString("home.logged", comment: ""), logged.count), systemImage: "circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Label(NSLocalizedString("home.today", comment: ""), systemImage: "circle.circle")
                Spacer()
                Label("D-Day", systemImage: "circle").foregroundStyle(.orange)
            }
            .font(.caption.weight(.medium))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.year")
    }
}
