import Foundation

nonisolated enum QuotaCLI {
    static func executable(_ name: String) -> String? {
        let home = AppPaths.home.path
        var paths = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"].map { $0 + "/" + name }
        if name == "codex" {
            paths += ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                      "/Applications/Codex.app/Contents/Resources/codex"]
        }
        return paths.first(where: FileManager.default.isExecutableFile(atPath:))
    }

    static func antigravity() async throws -> AntigravitySnapshot {
        guard let path = executable("agy") else { throw UsageError.decoding }
        let version = try await ProcessRunner.run(path, ["--version"])
        let parts = String(decoding: version.stdout, as: UTF8.self)
            .split(whereSeparator: { !$0.isNumber }).prefix(3).compactMap { Int($0) }
        // Only invoke /usage on versions known to support the command.
        guard parts.count == 3, !parts.lexicographicallyPrecedes([1,5,13]) else { throw UsageError.decoding }
        let args = parts.lexicographicallyPrecedes([1,5,22])
            ? ["-p", "/usage", "--output-format", "json"] : ["usage", "--json"]
        let output = try await ProcessRunner.run(path, args, timeout: 20)
        guard output.status == 0 else { throw UsageError.decoding }
        return try AccountQuota.antigravity(output.stdout, now: Date())
    }

    static func codex() async throws -> CodexSnapshot {
        guard let path = executable("codex") else { throw UsageError.decoding }
        return try await Task.detached(priority: .utility) {
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = ["app-server"]
            process.currentDirectoryURL = AppPaths.home
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            defer {
                try? input.fileHandleForWriting.close()
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            func send(_ line: String) throws {
                try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
            }
            try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"usage_viewer","version":"1"}}}"#)
            var buffer = Data()
            while buffer.count < 1_048_576 {
                let chunk = output.fileHandleForReading.availableData
                guard !chunk.isEmpty else { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    guard let rpc = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          let id = rpc["id"] as? Int, rpc["method"] == nil else { continue }
                    if id == 1, rpc["result"] != nil {
                        try send(#"{"method":"initialized","params":{}}"#)
                        try send(#"{"id":2,"method":"account/rateLimits/read","params":{}}"#)
                    } else if id == 2 {
                        return try AccountQuota.codex(line, now: Date())
                    } else { throw UsageError.decoding }
                }
            }
            throw UsageError.decoding
        }.value
    }
}
