// Compiled only into the simulator capture by ios-direct.py. The renderer,
// editor, save operation and persistence are the same as in the shipped app.
#if TEUM_CAPTURE && targetEnvironment(simulator)
import SwiftUI
import TeumCore
import TeumApple

@MainActor
enum CaptureDemo {
    static let compose = Notification.Name("TeumDemoCompose")
    static let calendar = Notification.Name("TeumDemoCalendar")
    private static var running = false

    static func play(tab: Binding<Int>, notes: DayNoteManager, dates: DDayManager) async {
        guard !running, ProcessInfo.processInfo.arguments.contains("--teum-capture"),
              notes.loadAllNotes(includeDeleted: true).isEmpty, dates.ddays.isEmpty else { return }
        running = true
        let folder = URL.documentsDirectory
        let day = Calendar.current
        let now = Date()
        let prompts = [
            "퇴근길에 한 정거장 먼저 내려 걸었다.",
            "산책 중에 떠오른 아이디어를 한 줄로 남겼다.",
            "비 그친 오후, 창가에서 책을 읽었다.",
            "이번 주말에는 자전거를 타고 강을 따라가자."
        ]
        let samples = (1...100).filter { $0 < 5 || ($0 * 13) % 19 < 8 }.map { offset in
            DayNote(date: day.date(byAdding: .day, value: -offset, to: now)!,
                    text: prompts[(offset - 1) % prompts.count])
        }
        notes.saveNotes(samples, suppressSyncQueue: true)
        dates.add(DDay(title: "한강 자전거 여행", date: day.date(byAdding: .day, value: 7, to: now)!))
        guard notes.loadAllNotes().count == samples.count, dates.ddays.count == 1 else { return }
        do {
            try Data("ready".utf8).write(to: folder.appendingPathComponent("ready"), options: .atomic)
            while !FileManager.default.fileExists(atPath: folder.appendingPathComponent("recording").path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            try await Task.sleep(for: .seconds(1.6))
            withAnimation { tab.wrappedValue = 1 }
            try await Task.sleep(for: .seconds(1.9))
            withAnimation { tab.wrappedValue = 2 }
            try await Task.sleep(for: .seconds(1.2))
            let sentence = "강을 따라 달리다 노을을 만났다."
            let center = NotificationCenter.default
            for index in sentence.indices {
                center.post(name: compose, object: String(sentence[...index]))
                try await Task.sleep(for: .milliseconds(96))
            }
            try await Task.sleep(for: .milliseconds(650))
            center.post(name: compose, object: nil)
            try await Task.sleep(for: .seconds(2))
            let persisted = notes.loadAllNotes()
            guard persisted.count == samples.count + 1,
                  persisted.filter({ $0.text == sentence }).count == 1 else { return }
            center.post(name: calendar, object: nil)
            try await Task.sleep(for: .seconds(2.2))
            withAnimation { tab.wrappedValue = 0 }
            try await Task.sleep(for: .seconds(1.8))
            try Data("saved".utf8).write(to: folder.appendingPathComponent("done"), options: .atomic)
        } catch {
            print("Capture interrupted: \(error.localizedDescription)")
        }
    }
}
#endif
