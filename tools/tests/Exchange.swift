import Foundation

@main enum Exchange {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func file(_ name: String) -> URL { root.appendingPathComponent(name) }
        let bytes = Data("틈 · 메모 👩🏽‍💻\u{0}photo".utf8) + Data(0...255)
        if CommandLine.arguments[2] == "write" {
            let phrase = try BackupCodec.generateSeed()
            let codec = try BackupCodec(seed: phrase)
            try phrase.write(to: file("words"), atomically: true, encoding: .utf8)
            try bytes.write(to: file("plain"))
            try codec.seal(bytes).write(to: file("swift.enc"))
        } else {
            let codec = try BackupCodec(seed: String(contentsOf: file("words"), encoding: .utf8))
            let input = try Data(contentsOf: file("kotlin.enc"))
            let restored = try codec.open(input)
            precondition(restored == bytes)
            var damaged = input
            damaged[0] ^= 1
            precondition((try? codec.open(damaged)) == nil)
            print("PASS Swift → Rust → JNI → Kotlin → JNI → Rust → Swift, including authentication failure")
        }
    }
}
