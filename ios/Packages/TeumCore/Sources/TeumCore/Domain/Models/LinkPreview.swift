import Foundation

public struct LinkPreview: Equatable, Codable {
    public let url: String
    public let title: String?
    public let description: String?
    public let imageURL: String?
    public let siteName: String?

    public init(
        url: String,
        title: String?,
        description: String?,
        imageURL: String?,
        siteName: String?
    ) {
        self.url = url
        self.title = title
        self.description = description
        self.imageURL = imageURL
        self.siteName = siteName
    }
}
