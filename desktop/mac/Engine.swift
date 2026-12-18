import Foundation

/// The UI never supplies an executable, a shell command, or a data directory.
/// One serial lane preserves the order of mutations and subsequent refreshes.
final class Engine {
    private let lane = DispatchQueue(label: "ai.twolab.teum.engine", qos: .userInitiated)
    private let executable: URL
    private let home: URL
    static let failure = #"{"ok":false,"error":"저장소에 접근할 수 없어요."}"#

    init(executable: URL, home: URL) {
        self.executable = executable
        self.home = home
    }

    func call(_ request: Data, complete: @escaping (String) -> Void) {
        lane.async { [self] in
            let json = (try? invoke(request)) ?? Self.failure
            DispatchQueue.main.async { complete(json) }
        }
    }

    private func invoke(_ request: Data) throws -> String {
        guard request.count <= 20_000_000 else {
            return #"{"ok":false,"error":"내용이 너무 커요."}"#
        }
        let child = Process()
        let input = Pipe()
        let output = Pipe()
        child.executableURL = executable
        #if TEUM_MAC_STORE
        // Pass only the container chosen by the host. Tokens travel over the
        // request pipe and are stored by the bundled engine in Keychain.
        child.environment = ["TEUM_HOME": home.path]
        #else
        child.environment = ProcessInfo.processInfo.environment.merging(["TEUM_HOME": home.path]) { _, new in new }
        #endif
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        defer {
            try? input.fileHandleForWriting.close()
            try? output.fileHandleForReading.close()
            if child.isRunning { child.terminate() }
        }
        try input.fileHandleForWriting.write(contentsOf: request)
        try input.fileHandleForWriting.close()
        // Drain before waiting. A notebook can exceed the system pipe buffer.
        let result = try output.fileHandleForReading.readToEnd() ?? Data()
        child.waitUntilExit()
        guard child.terminationStatus == 0,
              (try? JSONSerialization.jsonObject(with: result)) is [String: Any],
              let json = String(data: result, encoding: .utf8) else { return Self.failure }
        return json
    }
}
