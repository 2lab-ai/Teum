import Foundation
import TeumNative

/// How much was written on a day — the shade of a dot. One definition for the app and widgets.
public enum NoteIntensity: Int, Codable, Comparable {
    case empty = 0
    case light
    case medium
    case dark

    public static let lightMax = Int(teum_intensity_max(Int32(light.rawValue)))
    public static let mediumMax = Int(teum_intensity_max(Int32(medium.rawValue)))

    /// 0 → empty, 1–50 → light, 51–150 → medium, more → dark.
    public init(charCount: Int) {
        self = Self(rawValue: Int(teum_intensity(Int32(clamping: charCount))))!
    }

    public static func < (lhs: NoteIntensity, rhs: NoteIntensity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
