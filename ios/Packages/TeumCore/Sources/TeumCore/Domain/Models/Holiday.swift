import Foundation

public struct Holiday: Equatable, Codable {
    public let date: Date
    public let name: String

    public init(date: Date, name: String) {
        self.date = date
        self.name = name
    }
}
