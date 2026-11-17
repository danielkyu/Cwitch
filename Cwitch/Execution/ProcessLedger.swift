//
//  ProcessLedger.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import OSLog

/// A record on disk of the processes Cwitch is running, so any left behind when
/// Cwitch exits without its normal cleanup (a crash, a force-quit, or Xcode's
/// Stop button) can be stopped the next time it launches.
///
/// Stored in `~/Library/Application Support/<bundle identifier>/processes.json`.
struct ProcessLedger {
    /// A recorded process.
    nonisolated struct Entry: Codable, Equatable, Sendable {
        /// The process's name from the config.
        let name: String
        let identity: ProcessIdentity
    }

    let fileURL: URL

    init(fileURL: URL = Self.defaultFileURL) {
        self.fileURL = fileURL
    }

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "Cwitch", directoryHint: .isDirectory)
            .appending(path: "processes.json", directoryHint: .notDirectory)
    }

    /// The recorded processes, or none if the file is missing or unreadable.
    func read() -> [Entry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        do {
            return try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            Logger.processes.error("Ignoring unreadable process record: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Replaces the record with `entries`, removing the file when there are none.
    func write(_ entries: [Entry]) {
        do {
            if entries.isEmpty {
                if FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: fileURL)
                }
                return
            }
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
        } catch {
            Logger.processes.error("Couldn't update the process record: \(error.localizedDescription, privacy: .public)")
        }
    }
}
