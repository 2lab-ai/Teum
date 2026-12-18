import Foundation
import TeumNative

/// A Talk Alarm — promise 3 of `.prd/01-spec.md` §2 in its minimal form (D4): at a set time on
/// set weekdays the device asks for a voice note. Tapping the notification starts recording, after
/// an optional mini-game.
///
/// The value only describes the alarm. Each enabled alarm becomes one weekly repeating local
/// notification per weekday (`triggers`); the platform scheduler registers exactly those.
public struct TalkAlarm: Identifiable, Hashable, Sendable {
    /// What the alarm asks (`.prd/01-spec.md` §1): in the morning the one most important thing
    /// today, in the evening how the day went.
    public enum Question: String, Codable, CaseIterable, Sendable {
        case morning
        case evening

        /// The question a new alarm at `hour` starts with: morning before 15:00, evening after.
        public static func suggested(forHour hour: Int) -> Question {
            teum_alarm_evening(Int32(clamping: hour)) == 0 ? .morning : .evening
        }
    }

    /// One weekly notification: this weekday at this time, every week.
    public struct Trigger: Hashable, Sendable {
        /// Gregorian weekday, 1 = Sunday … 7 = Saturday.
        public let weekday: Int
        public let hour: Int
        public let minute: Int
    }

    /// iOS keeps at most 64 pending local notifications and every alarm needs up to 7.
    public static let maxCount = 8

    public let id: UUID
    public let hour: Int
    public let minute: Int
    /// Gregorian weekdays, 1 = Sunday … 7 = Saturday. Never empty; all seven means every day.
    public let weekdays: Set<Int>
    public let question: Question
    /// A puzzle to solve before recording; nil records straight away.
    public let game: MiniGame?
    public var isEnabled: Bool

    /// nil unless 0 ≤ hour < 24, 0 ≤ minute < 60 and the weekdays are a non-empty subset of 1…7.
    public init?(
        id: UUID = UUID(),
        hour: Int,
        minute: Int,
        weekdays: Set<Int>,
        question: Question? = nil,
        game: MiniGame? = nil,
        isEnabled: Bool = true
    ) {
        var mask: Int32 = 0
        for day in weekdays {
            guard (1 ... 7).contains(day) else { return nil }
            mask |= 1 << (day - 1) // Sunday is bit zero.
        }
        guard teum_alarm_valid(Int32(clamping: hour), Int32(clamping: minute), mask) != 0 else { return nil }
        self.id = id
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.question = question ?? .suggested(forHour: hour)
        self.game = game
        self.isEnabled = isEnabled
    }

    /// The notifications this alarm needs, Sunday first. None while it is off.
    public var triggers: [Trigger] {
        guard isEnabled else { return [] }
        return weekdays.sorted().map { Trigger(weekday: $0, hour: hour, minute: minute) }
    }

    /// Prefix of every notification request a Talk Alarm registers — the scheduler removes all
    /// requests with it before adding the current ones.
    public static let requestPrefix = "talkAlarm-"

    /// The notification request identifier of one trigger of this alarm.
    public func requestIdentifier(for trigger: Trigger) -> String {
        "\(Self.requestPrefix)\(id.uuidString)-\(trigger.weekday)"
    }
}

extension TalkAlarm: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, hour, minute, weekdays, question, game, isEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let alarm = try TalkAlarm(
            id: c.decode(UUID.self, forKey: .id),
            hour: c.decode(Int.self, forKey: .hour),
            minute: c.decode(Int.self, forKey: .minute),
            weekdays: c.decode(Set<Int>.self, forKey: .weekdays),
            question: c.decode(Question.self, forKey: .question),
            game: c.decodeIfPresent(MiniGame.self, forKey: .game),
            isEnabled: c.decode(Bool.self, forKey: .isEnabled)
        ) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "invalid Talk Alarm time or weekdays"))
        }
        self = alarm
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(hour, forKey: .hour)
        try c.encode(minute, forKey: .minute)
        try c.encode(weekdays.sorted(), forKey: .weekdays)
        try c.encode(question, forKey: .question)
        try c.encodeIfPresent(game, forKey: .game)
        try c.encode(isEnabled, forKey: .isEnabled)
    }
}

/// The puzzle a Talk Alarm can ask for before recording (`.prd/01-spec.md` §3.2).
public struct MiniGame: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// Two-number multiplication, typed answer.
        case multiplication
        /// Color Queens: one queen per row, column and color region.
        case colorQueens = "color_queens"
        /// A Go life-and-death problem.
        case goTsumego = "go_tsumego"
    }

    public enum Difficulty: String, Codable, CaseIterable, Sendable {
        case easy, medium, hard
    }

    public var kind: Kind
    public var difficulty: Difficulty

    public var id: String { "\(kind.rawValue).\(difficulty.rawValue)" }

    public init(kind: Kind, difficulty: Difficulty = .medium) {
        self.kind = kind
        self.difficulty = difficulty
    }
}
