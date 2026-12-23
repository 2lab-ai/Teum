import SwiftUI
import TeumApple
import TeumCore

private typealias HomeYear = (year: Int, totalDays: Int, elapsedDays: Int)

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

    @Environment(\.dynamicTypeSize) private var typeSize
    let record: () -> Void
    let write: () -> Void
    let openDay: (Date) -> Void
    let openDate: (UUID) -> Void

    var body: some View {
        let grid = TimeGrid.onThisDevice
        let progress = grid.yearProgress(at: now)
        let year: HomeYear = (progress.year, progress.totalDays, progress.elapsedDays)
        let today = grid.day(of: now)
        let logged = Set(streaks.streak.activeDays.filter { $0.year == year.year && $0 <= today }
            .map { grid.dayOfYear(grid.date(of: $0)) - 1 })
        let markers = Set(dates.ddays.filter { grid.day(of: $0.date).year == year.year }
            .map { grid.dayOfYear($0.date) - 1 })
        let voice = Streak(notes: notes.notes.filter(\.hasAudioRecording), today: now, grid: grid)
        NavigationStack {
            GeometryReader { proxy in
                let compact = proxy.size.height < 670
                let gutter: CGFloat = proxy.size.width < 355 ? 16 : 23
                let width = min(580, max(1, proxy.size.width - 2 * gutter))
                let landscape = proxy.size.width > 620 && proxy.size.height < 500 && !typeSize.isAccessibilitySize
                ScrollView {
                    if landscape {
                        HStack(alignment: .center, spacing: 28) {
                            VStack(spacing: 10) {
                                header(year.year, compact: true)
                                dots(year, logged, markers, grid, width: proxy.size.width / 2, height: proxy.size.height - 130)
                            }
                            VStack(spacing: 12) {
                                metrics(year, count: logged.count)
                                dateRow(grid)
                                actions(voice, today: today)
                            }
                        }
                        .padding(.horizontal, gutter)
                        .padding(.vertical, 8)
                        .frame(minHeight: proxy.size.height)
                    } else {
                        VStack(spacing: compact ? 12 : 20) {
                            header(year.year, compact: compact)
                            dots(year, logged, markers, grid, width: width,
                                 height: max(120, proxy.size.height - (compact ? 365 : 420)))
                            metrics(year, count: logged.count)
                            dateRow(grid)
                            Spacer(minLength: 0)
                            actions(voice, today: today)
                        }
                        .frame(width: width)
                        .padding(.top, compact ? 8 : 13)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color("backgroundPrimary"))
            .foregroundStyle(Color("textPrimary"))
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

    private func header(_ year: Int, compact: Bool) -> some View {
        HStack(spacing: 10) {
            Text(String(year))
                .font(.system(size: compact ? 42 : 54, weight: .bold))
                .tracking(-2)
                .monospacedDigit()
                .accessibilityIdentifier("home.year")
            Spacer(minLength: 0)
            Text(now, format: .dateTime.month(.abbreviated).day().weekday(.abbreviated))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color("textSecondary"))
                .multilineTextAlignment(.trailing)
            Menu {
                Button { showStreak = true } label: { Label("streak_calendar_title", systemImage: "calendar") }
                Button { showTutorial = true } label: { Label("home_start_tutorial", systemImage: "book") }
                Button { showWidgetSetupGuide = true } label: {
                    Label("home_how_to_add_widgets", systemImage: "square.grid.2x2")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color("backgroundSecondary"), in: Circle())
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("home.more"))
        }
    }

    private func dots(_ year: HomeYear, _ logged: Set<Int>, _ markers: Set<Int>,
                      _ grid: TimeGrid, width: CGFloat, height: CGFloat) -> some View {
        // Avoid lone dots on the last row. Preserve January-to-December order at every size.
        let options: [Int] = [23, 25, 27, 29, 31, 34, 37, 41, 46]
        let columns: Int = options.first { n in
            let rows: Int = (year.totalDays + n - 1) / n
            let unit: CGFloat = width / CGFloat(n)
            return CGFloat(rows) * unit <= height
        } ?? 46
        return YearDots(year: year, columns: columns, logged: logged, markers: markers) { index in
            let day = grid.adding(days: index - year.elapsedDays, to: grid.day(of: now))
            openDay(grid.date(of: day))
        }
    }

    private func metrics(_ year: HomeYear, count: Int) -> some View {
        Button { showStreak = true } label: {
            HStack(alignment: .top, spacing: 8) {
                metric("home.daysLeft", year.totalDays - year.elapsedDays - 1)
                metric("home.daysLogged", count)
                metric("home.dailyStreak", streaks.currentStreak)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("streak_calendar_title"))
        .accessibilityIdentifier("home.metrics")
    }

    private func metric(_ label: LocalizedStringKey, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(Color("textSecondary"))
            Text(String(value)).font(.title.weight(.semibold)).monospacedDigit()
                .minimumScaleFactor(0.55).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func dateRow(_ grid: TimeGrid) -> some View {
        let sorted = dates.ddays.sorted { $0.date < $1.date }
        let date = sorted.first(where: { $0.daysRemaining(from: now, grid: grid) >= 0 }) ?? sorted.last
        return Button {
            if let date { openDate(date.id) } else { addDate = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "flag").font(.body.weight(.medium))
                if let date {
                    Text(date.title).lineLimit(2)
                    Spacer()
                    Text(DDay.label(daysRemaining: date.daysRemaining(from: now, grid: grid)))
                        .font(.headline).monospacedDigit()
                } else {
                    Text("dday_create_button")
                    Spacer()
                }
                Image(systemName: date == nil ? "plus" : "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color("textSecondary"))
            }
            .font(.body.weight(.medium))
            .frame(minHeight: 54)
            .padding(.vertical, 3)
            // A Divider takes its direction from the row and drew one vertical line through the middle.
            .overlay(alignment: .top) { Rectangle().fill(Color("borderColor")).frame(height: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(Color("borderColor")).frame(height: 0.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.dday")
    }

    private func actions(_ voice: Streak, today: CalendarDate) -> some View {
        let recorded = voice.activeDays.contains(today)
        let prompt = recorded ? "home.voice.done" : voice.currentStreak > 0 ? "home.voice.keep" : "home.voice.first"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: recorded ? "checkmark.circle.fill" : "mic")
                Text(String(format: NSLocalizedString("home.voice.streak", comment: ""), voice.currentStreak))
                    .fontWeight(.semibold)
                Text(NSLocalizedString(prompt, comment: ""))
                    .foregroundStyle(Color("textSecondary"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.footnote)
            .accessibilityElement(children: .combine)
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button(action: record) {
                    Label("home.record", systemImage: "waveform")
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Color("backgroundPrimary"))
                        .background(Color("textPrimary"), in: RoundedRectangle(cornerRadius: 16))
                }
                .accessibilityIdentifier("home.record")
                Button(action: write) {
                    Label("home.write", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color("borderColor")))
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("home.write")
            }
            .buttonStyle(.plain)
            .font(.headline)
        }
    }
}

private struct YearDots: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let year: HomeYear
    let columns: Int
    let logged: Set<Int>
    let markers: Set<Int>
    let select: (Int) -> Void

    var body: some View {
        let rows = (year.totalDays + columns - 1) / columns
        VStack(spacing: 13) {
            GeometryReader { proxy in
                Canvas { context, size in
                    let step = size.width / CGFloat(columns)
                    let ink = Color("textPrimary")
                    for index in 0 ..< year.totalDays {
                        let cell = CGRect(x: CGFloat(index % columns) * step, y: CGFloat(index / columns) * step,
                                          width: step, height: step)
                        let active = logged.contains(index)
                        let today = index == year.elapsedDays
                        let inset = cell.width * (today ? 0.30 : active ? 0.18 : 0.235)
                        let shade = active ? ink : ink.opacity(index < year.elapsedDays ? 0.34 : 0.12)
                        context.fill(Path(ellipseIn: cell.insetBy(dx: inset, dy: inset)), with: .color(shade))
                        if markers.contains(index) {
                            let square = cell.insetBy(dx: step * 0.05, dy: step * 0.05)
                            context.stroke(Path(roundedRect: square, cornerRadius: step * 0.16),
                                           with: .color(ink), lineWidth: step * 0.085)
                        }
                        if today {
                            let gap = step * (markers.contains(index) ? 0.165 : 0.08)
                            context.stroke(Path(ellipseIn: cell.insetBy(dx: gap, dy: gap)),
                                           with: .color(ink), lineWidth: step * 0.11)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    let step = proxy.size.width / CGFloat(columns)
                    guard step > 0, point.x >= 0, point.y >= 0, point.x < proxy.size.width else { return }
                    let index = Int(point.y / step) * columns + Int(point.x / step)
                    if index < year.totalDays { select(index) }
                }
            }
            .aspectRatio(CGFloat(columns) / CGFloat(rows), contentMode: .fit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(String(format: NSLocalizedString("home.logged", comment: ""), logged.count)))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { select(year.elapsedDays) }
            let legend = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 10))
            legend {
                Label("home.loggedKey", systemImage: "circle.fill")
                Label("home.today", systemImage: "circle.circle")
                Label("D-Day", systemImage: "square")
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text("\(year.elapsedDays + 1) / \(year.totalDays)").monospacedDigit()
            }
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color("textSecondary"))
        }
    }
}
