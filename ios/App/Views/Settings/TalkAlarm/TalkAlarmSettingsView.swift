import SwiftUI
import TeumApple
import TeumCore
import UserNotifications

#if !EXTENSION
    /// Settings → Talk Alarm: the alarms that ask for a voice note at set times (`.prd/01-spec.md` D4).
    struct TalkAlarmSettingsView: View {
        @EnvironmentObject private var store: TalkAlarmStore
        @State private var editing: TalkAlarmDraft?
        @State private var notificationsDenied = false

        var body: some View {
            List {
                Section {
                    Text(NSLocalizedString("talk_alarm.settings_description", comment: ""))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if notificationsDenied {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label(NSLocalizedString("talk_alarm.notifications_off", comment: ""), systemImage: "bell.slash")
                                .foregroundColor(.orange)
                        }
                    }
                    if let error = store.schedulingError {
                        Text(String(format: NSLocalizedString("talk_alarm.scheduling_failed", comment: ""), error))
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    ForEach(store.alarms) { alarm in
                        TalkAlarmRow(alarm: alarm) { isOn in
                            Task { await store.setEnabled(isOn, id: alarm.id) }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { editing = TalkAlarmDraft(alarm) }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { store.alarms[$0].id }
                        Task { for id in ids { await store.delete(id: id) } }
                    }

                    if store.alarms.count < TalkAlarm.maxCount {
                        Button {
                            editing = TalkAlarmDraft()
                        } label: {
                            Label(NSLocalizedString("talk_alarm.add", comment: ""), systemImage: "plus.circle.fill")
                        }
                    } else {
                        Text(String(format: NSLocalizedString("talk_alarm.limit", comment: ""), TalkAlarm.maxCount))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(NSLocalizedString("settings_talk_alarm", comment: ""))
            .sheet(item: $editing) { draft in
                TalkAlarmEditor(draft: draft) { alarm in
                    editing = nil
                    Task {
                        await requestNotificationPermissionIfNeeded()
                        await store.save(alarm)
                    }
                } onDelete: { id in
                    editing = nil
                    Task { await store.delete(id: id) }
                }
            }
            .task { await refreshPermission() }
        }

        /// Notifications are asked for when the first alarm is saved, not at launch.
        private func requestNotificationPermissionIfNeeded() async {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            await refreshPermission()
        }

        private func refreshPermission() async {
            notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
    }

    // MARK: - Row

    private struct TalkAlarmRow: View {
        let alarm: TalkAlarm
        let onToggle: (Bool) -> Void

        var body: some View {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(TalkAlarmText.time(alarm))
                        .font(.title2)
                        .monospacedDigit()
                    Text(TalkAlarmText.weekdays(alarm.weekdays) + " · " + TalkAlarmText.question(alarm.question))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let game = alarm.game {
                        Label(TalkAlarmText.game(game.kind), systemImage: "puzzlepiece")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(get: { alarm.isEnabled }, set: onToggle))
                    .labelsHidden()
            }
            .opacity(alarm.isEnabled ? 1 : 0.5)
        }
    }

    // MARK: - Editor

    /// The editable fields of one alarm; `TalkAlarm` itself only holds valid values.
    struct TalkAlarmDraft: Identifiable {
        let id: UUID
        let isNew: Bool
        var time: Date
        var weekdays: Set<Int>
        var question: TalkAlarm.Question
        var game: MiniGame?

        init() {
            id = UUID()
            isNew = true
            time = Calendar(identifier: .gregorian).date(from: DateComponents(hour: 7, minute: 0)) ?? Date()
            weekdays = Set(1 ... 7)
            question = .morning
            game = nil
        }

        init(_ alarm: TalkAlarm) {
            id = alarm.id
            isNew = false
            time = Calendar(identifier: .gregorian).date(from: DateComponents(hour: alarm.hour, minute: alarm.minute)) ?? Date()
            weekdays = alarm.weekdays
            question = alarm.question
            game = alarm.game
        }

        /// Saving turns the alarm on, as in the Clock app: an edited alarm is one the user wants.
        func alarm(isEnabled: Bool = true) -> TalkAlarm? {
            let c = Calendar(identifier: .gregorian).dateComponents([.hour, .minute], from: time)
            return TalkAlarm(id: id, hour: c.hour ?? 0, minute: c.minute ?? 0, weekdays: weekdays, question: question, game: game, isEnabled: isEnabled)
        }
    }

    private struct TalkAlarmEditor: View {
        @State var draft: TalkAlarmDraft
        let onSave: (TalkAlarm) -> Void
        let onDelete: (UUID) -> Void
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            NavigationStack {
                Form {
                    DatePicker(NSLocalizedString("talk_alarm.time", comment: ""), selection: $draft.time, displayedComponents: .hourAndMinute)

                    Section(NSLocalizedString("talk_alarm.weekdays", comment: "")) {
                        HStack(spacing: 6) {
                            ForEach(TalkAlarmText.weekdayOrder, id: \.self) { weekday in
                                let isOn = draft.weekdays.contains(weekday)
                                Button(TalkAlarmText.weekdaySymbol(weekday)) {
                                    if isOn { draft.weekdays.remove(weekday) } else { draft.weekdays.insert(weekday) }
                                }
                                .buttonStyle(.borderless)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(isOn ? Color.accentColor.opacity(0.2) : Color.clear)
                                .clipShape(Capsule())
                            }
                        }
                    }

                    Section(NSLocalizedString("talk_alarm.question", comment: "")) {
                        Picker(NSLocalizedString("talk_alarm.question", comment: ""), selection: $draft.question) {
                            ForEach(TalkAlarm.Question.allCases, id: \.self) { question in
                                Text(TalkAlarmText.question(question)).tag(question)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }

                    Section {
                        Picker(NSLocalizedString("talk_alarm.game", comment: ""), selection: gameKind) {
                            Text(NSLocalizedString("talk_alarm.game.none", comment: "")).tag(MiniGame.Kind?.none)
                            ForEach(MiniGame.Kind.allCases, id: \.self) { kind in
                                Text(TalkAlarmText.game(kind)).tag(MiniGame.Kind?.some(kind))
                            }
                        }
                        if draft.game != nil {
                            Picker(NSLocalizedString("brain_games.difficulty", comment: ""), selection: difficulty) {
                                ForEach(MiniGame.Difficulty.allCases, id: \.self) { level in
                                    Text(NSLocalizedString("talk_alarm.difficulty.\(level.rawValue)", comment: "")).tag(level)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    } footer: {
                        Text(NSLocalizedString("talk_alarm.game_description", comment: ""))
                    }

                    if !draft.isNew {
                        Button(NSLocalizedString("label_delete", comment: ""), role: .destructive) {
                            onDelete(draft.id)
                        }
                    }
                }
                .navigationTitle(NSLocalizedString(draft.isNew ? "talk_alarm.new" : "talk_alarm.edit", comment: ""))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(NSLocalizedString("button_cancel", comment: "")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(NSLocalizedString("label_save", comment: "")) {
                            if let alarm = draft.alarm() { onSave(alarm) }
                        }
                        .disabled(draft.alarm() == nil)
                    }
                }
            }
        }

        private var gameKind: Binding<MiniGame.Kind?> {
            Binding(
                get: { draft.game?.kind },
                set: { kind in draft.game = kind.map { MiniGame(kind: $0, difficulty: draft.game?.difficulty ?? .medium) } }
            )
        }

        private var difficulty: Binding<MiniGame.Difficulty> {
            Binding(
                get: { draft.game?.difficulty ?? .medium },
                set: { level in draft.game?.difficulty = level }
            )
        }
    }

    // MARK: - Text

    enum TalkAlarmText {
        static func time(_ alarm: TalkAlarm) -> String {
            String(format: "%02d:%02d", alarm.hour, alarm.minute)
        }

        static func question(_ question: TalkAlarm.Question) -> String {
            NSLocalizedString("talk_alarm.question_label.\(question.rawValue)", comment: "")
        }

        static func game(_ kind: MiniGame.Kind) -> String {
            NSLocalizedString("brain_games.kind.\(kind.rawValue)", comment: "")
        }

        /// Weekdays from the user's first day of the week (`SharedSettings.weekStartsMonday`).
        static var weekdayOrder: [Int] {
            SharedSettings.weekStartsMonday ? [2, 3, 4, 5, 6, 7, 1] : [1, 2, 3, 4, 5, 6, 7]
        }

        static func weekdaySymbol(_ weekday: Int) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = LanguageService.shared.locale
            return calendar.veryShortWeekdaySymbols[weekday - 1]
        }

        static func weekdays(_ weekdays: Set<Int>) -> String {
            if weekdays.count == 7 { return NSLocalizedString("talk_alarm.every_day", comment: "") }
            return weekdayOrder.filter(weekdays.contains).map(weekdaySymbol).joined(separator: " ")
        }
    }
#endif
