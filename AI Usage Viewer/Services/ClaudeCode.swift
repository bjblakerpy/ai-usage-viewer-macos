// ClaudeCode.swift
// AI Usage Viewer
//

import Foundation
import os

nonisolated let usageLog = Logger(subsystem: "model40.Claude-Usage-Viewer", category: "usage")

// A short plain-text trail in the support folder (last 200 lines), so
// problems can be diagnosed without Console. Callers must never pass
// token values: error types, HTTP codes and OAuth error codes only.
nonisolated enum Diagnostics {
    private static let queue = DispatchQueue(label: "Diagnostics")

    static func note(_ message: String) {
        usageLog.notice("\(message, privacy: .public)")
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        queue.async {
            let url = AppPaths.supportDir.appendingPathComponent("diagnostics.log")
            try? FileManager.default.createDirectory(at: AppPaths.supportDir, withIntermediateDirectories: true)
            let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let lines = (old + line).split(separator: "\n", omittingEmptySubsequences: true).suffix(200)
            try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

nonisolated enum AppPaths {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static var supportDir: URL {
        home.appendingPathComponent("Library/Application Support/AI Usage Viewer", isDirectory: true)
    }

    // The folder's name before the app was renamed (see SupportFolderMigration).
    static var legacySupportDir: URL {
        home.appendingPathComponent("Library/Application Support/Claude Usage Viewer", isDirectory: true)
    }

    static func migrateLegacySupportDir() {
        let outcome = SupportFolderMigration.run(from: legacySupportDir, to: supportDir,
                                                 settingsURL: statusLineInstaller.settingsURL)
        switch outcome {
        case .nothingToDo: break
        // Logged only: writing diagnostics.log would create the new folder
        // and stop the move from being retried.
        case .failed(let why): usageLog.error("support folder migration: \(why, privacy: .public)")
        case .moved(let updated):
            Diagnostics.note("moved support folder from \(legacySupportDir.lastPathComponent)" + (updated ? "; status line updated" : ""))
        }
    }

    static var historyFile: URL { supportDir.appendingPathComponent("history.json") }

    // Claude Code honours CLAUDE_CONFIG_DIR; default is ~/.claude.
    static var claudeConfigDir: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        }
        return home.appendingPathComponent(".claude", isDirectory: true)
    }

    static var statusLineInstaller: StatusLineInstaller {
        StatusLineInstaller(settingsURL: claudeConfigDir.appendingPathComponent("settings.json"),
                            supportDir: supportDir)
    }
}
