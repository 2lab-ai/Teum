import Foundation
import TeumNative

/// JSON operations use the same flat request and result objects as Android.
/// The native result is owned by Rust and must be freed on every exit path.
enum TeumBridge {
    enum Failure: Error {
        case invalidResponse
        case rejected(String)
    }

    static func call(_ operation: String, _ parameters: [String: String] = [:]) throws -> [String: Any] {
        var request = parameters
        request["op"] = operation
        var input = try JSONSerialization.data(withJSONObject: request)
        input.append(0)
        let output = input.withUnsafeBytes { bytes in
            teum_call(bytes.bindMemory(to: CChar.self).baseAddress)
        }
        guard let output else { throw Failure.invalidResponse }
        defer { teum_free(output) }

        let data = Data(bytes: output, count: strlen(output))
        guard let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.invalidResponse
        }
        if let error = result["error"] {
            guard let description = error as? String else { throw Failure.invalidResponse }
            throw Failure.rejected(description)
        }
        return result
    }
}
