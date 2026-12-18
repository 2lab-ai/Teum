import Foundation

/// The app's `teum://` links (`.prd/01-spec.md` D6) — the one place that writes and reads them.
/// Widgets, live activities and onboarding build their URL with `url`; the app turns an incoming
/// URL back into a link with `init?(url:)`.
public enum DeepLink: Hashable, Sendable {
    /// `teum://quicknote[?template=<id>]` — open the quick-note input.
    case quickNote(template: String?)
    /// `teum://voicenote` — start a voice note.
    case voiceNote
    /// `teum://dday?id=<UUID>` — open a D-Day.
    case dday(UUID)
    /// An exact calendar reference. A date alone cannot distinguish two notes.
    case note(UUID)
    /// `teum://daynote?date=YYYY-MM-DD` — open the notes of a day.
    case day(CalendarDate)
    /// `teum://week` — open this week's notes (the week widgets).
    case week

    /// The app's only URL scheme, registered in App/Info.plist (CFBundleURLSchemes).
    public static let scheme = "teum"

    public var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        switch self {
        case let .quickNote(template):
            c.host = "quicknote"
            if let template, !template.isEmpty {
                c.queryItems = [URLQueryItem(name: "template", value: template)]
            }
        case .voiceNote:
            c.host = "voicenote"
        case let .dday(id):
            c.host = "dday"
            c.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        case let .note(id):
            c.host = "note"
            c.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        case let .day(date):
            c.host = "daynote"
            c.queryItems = [URLQueryItem(name: "date", value: date.text)]
        case .week:
            c.host = "week"
        }
        // Always valid: a scheme and a host, no path.
        return c.url!
    }

    /// nil for anything else: another scheme, an unknown host, a missing or malformed parameter.
    /// Scheme and host are case-insensitive, as in every URL.
    public init?(url: URL) {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.lowercased() == Self.scheme,
              let host = c.host?.lowercased()
        else { return nil }
        func query(_ name: String) -> String? {
            c.queryItems?.first { $0.name == name }?.value
        }
        switch host {
        case "quicknote":
            let template = query("template")
            self = .quickNote(template: template?.isEmpty == false ? template : nil)
        case "voicenote":
            self = .voiceNote
        case "dday":
            guard let id = query("id").flatMap(UUID.init(uuidString:)) else { return nil }
            self = .dday(id)
        case "note":
            guard c.path.isEmpty, c.user == nil, c.password == nil, c.port == nil, c.fragment == nil,
                  c.queryItems?.count == 1, let id = query("id").flatMap(UUID.init(uuidString:))
            else { return nil }
            self = .note(id)
        case "daynote":
            guard let date = query("date").flatMap(CalendarDate.init(text:)) else { return nil }
            self = .day(date)
        case "week":
            self = .week
        default:
            return nil
        }
    }
}
