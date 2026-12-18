import Foundation
@testable import TeumCore
import Testing

/// `teum://` links: one writer, one reader.
@Suite("Deep links")
struct DeepLinkTests {
    static let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!

    static let all: [DeepLink] = [
        .quickNote(template: nil),
        .quickNote(template: "grateful"),
        .voiceNote,
        .dday(id),
        .note(id),
        .day(CalendarDate(year: 2026, month: 3, day: 1)!),
        .week,
    ]

    @Test("Every link reads back as itself")
    func roundTrip() {
        for link in Self.all {
            #expect(DeepLink(url: link.url) == link, "\(link.url)")
        }
    }

    @Test("The URLs the widgets and onboarding open")
    func urls() {
        #expect(DeepLink.quickNote(template: nil).url.absoluteString == "teum://quicknote")
        #expect(DeepLink.quickNote(template: "").url.absoluteString == "teum://quicknote")
        #expect(DeepLink.quickNote(template: "grateful").url.absoluteString == "teum://quicknote?template=grateful")
        #expect(DeepLink.voiceNote.url.absoluteString == "teum://voicenote")
        #expect(DeepLink.dday(Self.id).url.absoluteString == "teum://dday?id=6F9619FF-8B86-D011-B42D-00C04FC964FF")
        #expect(DeepLink.day(CalendarDate(year: 2026, month: 3, day: 1)!).url.absoluteString == "teum://daynote?date=2026-03-01")
        #expect(DeepLink.note(Self.id).url.absoluteString == "teum://note?id=6F9619FF-8B86-D011-B42D-00C04FC964FF")
        #expect(DeepLink.week.url.absoluteString == "teum://week")
    }

    @Test("Scheme and host are case-insensitive; an empty template is no template")
    func lenientReading() {
        #expect(DeepLink(url: URL(string: "TEUM://QuickNote")!) == .quickNote(template: nil))
        #expect(DeepLink(url: URL(string: "teum://quicknote?template=")!) == .quickNote(template: nil))
        #expect(DeepLink(url: URL(string: "teum://dday?id=6f9619ff-8b86-d011-b42d-00c04fc964ff")!) == .dday(Self.id))
    }

    @Test("Anything else is not a link")
    func rejects() {
        for text in [
            "mono://quicknote", // the old scheme (D6)
            "https://teum.app/quicknote",
            "teum://settings",
            "teum://dday",
            "teum://note",
            "teum://note?id=nope",
            "teum://note?id=\(Self.id)&id=\(Self.id)",
            "teum://note/other?id=\(Self.id)",
            "teum://note?id=\(Self.id)&text=untrusted",
            "teum://dday?id=nope",
            "teum://daynote?date=2026-02-30",
            "teum://daynote?date=2026-3-1",
            "teum://talkalarm/answer/s-1", // the Talk Alarm live activity is gone (W4.9)
        ] {
            #expect(DeepLink(url: URL(string: text)!) == nil, "\(text)")
        }
    }
}
