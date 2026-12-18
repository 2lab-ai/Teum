import Foundation
@testable import TeumCore
import Testing

/// Exercise the actual Swift → Rust interface against the independent Node reference.
struct BackupVectorTests {
    private struct Vectors: Decodable {
        struct Key: Decodable { let seedWords: [String] }
        struct Envelope: Decodable { let key: String; let payloadHex: String; let fileHex: String }
        struct Seeds: Decodable { let valid: [[String]]; let invalid: [[String]] }
        let keys: [String: Key]
        let envelopes: [Envelope]
        let seeds: Seeds
    }

    private func vectors() throws -> Vectors {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 5 { root.deleteLastPathComponent() }
        let url = root.appendingPathComponent("contract/vectors/backup.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    @Test func referenceFiles() throws {
        let vectors = try vectors()
        let codecs = try vectors.keys.mapValues { try BackupCodec(seed: $0.seedWords.joined(separator: " ")) }
        for example in vectors.envelopes {
            let codec = try #require(codecs[example.key])
            let file = Data(hex: example.fileHex)
            let payload = try codec.open(file)
            #expect(payload == Data(hex: example.payloadHex))
            var altered = file
            altered[14] ^= 1
            #expect(throws: (any Error).self) { try codec.open(altered) }
            let wrongKey = try #require(codecs[example.key == "A" ? "B" : "A"])
            #expect(throws: (any Error).self) { try wrongKey.open(file) }
        }
    }

    @Test func randomNonceRoundTrip() throws {
        let codec = try BackupCodec(seed: BackupCodec.generateSeed())
        let payload = Data("round trip ✓".utf8)
        let a = try codec.seal(payload)
        let b = try codec.seal(payload)
        #expect(a != b)
        #expect(try codec.open(a) == payload)
    }

    @Test func seedValidation() throws {
        let seeds = try vectors().seeds
        for words in seeds.valid {
            let typed = " \u{feff}" + words.joined(separator: "\n ").uppercased() + " \t"
            #expect(BackupCodec.validatedSeed(typed) == words.joined(separator: " "))
        }
        for words in seeds.invalid {
            let seed = words.joined(separator: " ")
            #expect(BackupCodec.validatedSeed(seed) == nil)
            #expect(throws: (any Error).self) { try BackupCodec(seed: seed) }
        }
        let generated = try BackupCodec.generateSeed()
        #expect(generated.split(separator: " ").count == 20)
        #expect(BackupCodec.validatedSeed(generated) == generated)
    }
}

private extension Data {
    init(hex: String) {
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index ..< next], radix: 16)!)
            index = next
        }
        self = data
    }
}
