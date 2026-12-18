import Foundation
@testable import TeumCore
import Testing

/// Talk Alarm (`.prd/01-spec.md` D4): time and weekdays → one weekly notification per weekday.
@Suite("Talk Alarm")
struct TalkAlarmTests {
    @Test("Valid time and weekdays only")
    func validation() {
        #expect(TalkAlarm(hour: 7, minute: 30, weekdays: [2, 3, 4, 5, 6]) != nil)
        #expect(TalkAlarm(hour: 0, minute: 0, weekdays: [1]) != nil)
        #expect(TalkAlarm(hour: 23, minute: 59, weekdays: Set(1 ... 7)) != nil)
        #expect(TalkAlarm(hour: 24, minute: 0, weekdays: [1]) == nil)
        #expect(TalkAlarm(hour: -1, minute: 0, weekdays: [1]) == nil)
        #expect(TalkAlarm(hour: 7, minute: 60, weekdays: [1]) == nil)
        #expect(TalkAlarm(hour: 7, minute: 0, weekdays: []) == nil)
        #expect(TalkAlarm(hour: 7, minute: 0, weekdays: [0]) == nil)
        #expect(TalkAlarm(hour: 7, minute: 0, weekdays: [8]) == nil)
    }

    @Test("One weekly trigger per weekday, none while off")
    func triggers() throws {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        var alarm = try #require(TalkAlarm(id: id, hour: 7, minute: 30, weekdays: [6, 2, 4]))
        #expect(alarm.triggers == [
            TalkAlarm.Trigger(weekday: 2, hour: 7, minute: 30),
            TalkAlarm.Trigger(weekday: 4, hour: 7, minute: 30),
            TalkAlarm.Trigger(weekday: 6, hour: 7, minute: 30),
        ])
        #expect(alarm.requestIdentifier(for: alarm.triggers[0]) == "talkAlarm-6F9619FF-8B86-D011-B42D-00C04FC964FF-2")
        #expect(alarm.triggers.allSatisfy { alarm.requestIdentifier(for: $0).hasPrefix(TalkAlarm.requestPrefix) })
        alarm.isEnabled = false
        #expect(alarm.triggers.isEmpty)
        // Every alarm fits in iOS's 64 pending notifications.
        #expect(TalkAlarm.maxCount * 7 <= 64)
    }

    @Test("A new alarm asks the morning question before 15:00, the evening one after")
    func suggestedQuestion() {
        #expect(TalkAlarm(hour: 7, minute: 0, weekdays: [1])?.question == .morning)
        #expect(TalkAlarm(hour: 14, minute: 59, weekdays: [1])?.question == .morning)
        #expect(TalkAlarm(hour: 15, minute: 0, weekdays: [1])?.question == .evening)
        #expect(TalkAlarm(hour: 7, minute: 0, weekdays: [1], question: .evening)?.question == .evening)
    }

    @Test("JSON round trip; invalid stored values are rejected")
    func codable() throws {
        let alarm = try #require(TalkAlarm(hour: 21, minute: 5, weekdays: [1, 7], game: MiniGame(kind: .goTsumego, difficulty: .hard)))
        let data = try JSONEncoder().encode(alarm)
        #expect(try JSONDecoder().decode(TalkAlarm.self, from: data) == alarm)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"go_tsumego\""))
        #expect(json.contains("[1,7]"))

        let id = UUID().uuidString
        let bad = #"{"id":"\#(id)","hour":25,"minute":0,"weekdays":[1],"question":"morning","isEnabled":true}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(TalkAlarm.self, from: Data(bad.utf8)) }
        let noGame = #"{"id":"\#(id)","hour":6,"minute":0,"weekdays":[2],"question":"evening","isEnabled":false}"#
        let decoded = try JSONDecoder().decode(TalkAlarm.self, from: Data(noGame.utf8))
        #expect(decoded.game == nil && decoded.question == .evening && !decoded.isEnabled)
    }
}
