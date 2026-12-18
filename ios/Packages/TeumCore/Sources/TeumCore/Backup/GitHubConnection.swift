import Foundation

/// A single private Teum backup. The token and seed never become part of a file name or URL.
public struct GitHubConnection: Sendable {
    public let owner: String
    public let repo: String
    public let token: String
    public let seed: String

    public init?(owner: String, repo: String, token: String, seed: String) {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !owner.isEmpty, owner.utf8.count <= 39,
              owner.rangeOfCharacter(from: allowed.inverted) == nil,
              repo.hasPrefix("mono-backup-"), repo.utf8.count > "mono-backup-".utf8.count, repo.utf8.count <= 100,
              repo.rangeOfCharacter(from: allowed.union(CharacterSet(charactersIn: "_.")).inverted) == nil,
              !token.isEmpty, token.utf8.count <= 1024, token.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
              let normalized = BackupCodec.validatedSeed(seed) else { return nil }
        self.owner = owner
        self.repo = repo
        self.token = token
        self.seed = normalized
    }

    public struct Link: Sendable {
        public let packet: Data
        public let code: String
        public let expires: Date
    }

    public static let maximumPacketBytes = 8192

    /// Only the encrypted packet belongs in a .teum-link file. Display the code separately.
    public func createLink() throws -> Link {
        let result = try TeumBridge.call("pair.create", ["token": token, "seed": seed, "repo": owner + "/" + repo])
        guard let packet = result["packet"] as? String, !packet.isEmpty,
              packet.utf8.count <= Self.maximumPacketBytes,
              let code = result["code"] as? String, !code.isEmpty,
              let expires = result["expires"] as? NSNumber else { throw TeumBridge.Failure.invalidResponse }
        return Link(packet: Data(packet.utf8), code: code, expires: Date(timeIntervalSince1970: expires.doubleValue))
    }

    /// Rust authenticates the packet and checks its expiry. The caller must also verify
    /// the GitHub account, repository visibility and encrypted backup before committing.
    public static func openLink(packet: Data, code: String) throws -> GitHubConnection {
        guard !packet.isEmpty, packet.count <= maximumPacketBytes,
              let encoded = String(data: packet, encoding: .utf8),
              !code.isEmpty, code.utf8.count <= 128 else { throw TeumBridge.Failure.invalidResponse }
        let result = try TeumBridge.call("pair.open", ["packet": encoded, "code": code])
        guard let repo = result["repo"] as? String, let token = result["token"] as? String,
              let seed = result["seed"] as? String else { throw TeumBridge.Failure.invalidResponse }
        let parts = repo.components(separatedBy: "/")
        guard parts.count == 2, let connection = Self(owner: parts[0], repo: parts[1], token: token, seed: seed)
        else { throw TeumBridge.Failure.invalidResponse }
        return connection
    }
}
