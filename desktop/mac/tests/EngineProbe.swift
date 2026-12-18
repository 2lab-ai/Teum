import Foundation

/// No GUI, secrets or user data. Exercise the actual packaged engine and the
/// Swift host's asynchronous UTF-8 transport, including a response over 64 KB.
@main
struct EngineProbe {
    static func main() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let engine = Engine(executable: URL(fileURLWithPath: CommandLine.arguments[1]), home: home)
        let note = String(repeating: "따옴표 \"\\\n🥐</script>", count: 4500)
        let requests: [[String: Any]] = [
            ["op": "save", "text": note, "id": 1],
            ["op": "state", "id": 2],
            ["op": "search", "query": "no-match", "id": 3]
        ]
        var seen = 0
        for request in requests {
            let data = try JSONSerialization.data(withJSONObject: request)
            engine.call(data) { json in
                let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
                let notes = value?["notes"] as? [[String: Any]]
                seen += 1
                precondition(request["id"] as? Int == seen)
                if seen < 3 {
                    precondition(notes?.first?["text"] as? String == note)
                } else {
                    precondition(notes?.isEmpty == true)
                    try? FileManager.default.removeItem(at: home)
                    print("Teum desktop IPC: save, read, search, Unicode payload and ordering passed")
                    exit(0)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { exit(1) }
        dispatchMain()
    }
}
