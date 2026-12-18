import Foundation

/// An opaque sRGB color written `#RRGGBB` in upper-case hex.
public struct HexColor: Hashable, Sendable {
    /// `#RRGGBB`, upper case.
    public let text: String

    /// Accepts `#RRGGBB` in either case; nil for anything else.
    public init?(_ text: String) {
        let upper = text.uppercased()
        let bytes = upper.utf8
        guard bytes.count == 7, bytes.first == 0x23,
              bytes.dropFirst().allSatisfy({ (0x30 ... 0x39).contains($0) || (0x41 ... 0x46).contains($0) })
        else { return nil }
        self.text = upper
    }

    /// Components from 0 to 1, each rounded to the nearest of 256 levels. Values outside 0…1 are
    /// clamped; NaN counts as 0.
    public init(red: Double, green: Double, blue: Double) {
        func byte(_ x: Double) -> Int {
            x.isNaN ? 0 : Int((min(max(x, 0), 1) * 255).rounded())
        }
        let digits = Array("0123456789ABCDEF")
        text = "#" + String([byte(red), byte(green), byte(blue)].flatMap { [digits[$0 / 16], digits[$0 % 16]] })
    }

    public var red: Double { component(0) }
    public var green: Double { component(1) }
    public var blue: Double { component(2) }

    private func component(_ index: Int) -> Double {
        let start = text.index(text.startIndex, offsetBy: 1 + 2 * index)
        return Double(Int(text[start ..< text.index(start, offsetBy: 2)], radix: 16)!) / 255
    }
}

extension HexColor: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = HexColor(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not #RRGGBB: \(text)")
        }
        self = color
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
