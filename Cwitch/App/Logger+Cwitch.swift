//
//  Logger+Cwitch.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import OSLog

/// Cwitch's loggers, one per area. View them in the Console app by filtering
/// on the app's bundle identifier (the subsystem).
///
/// These are `nonisolated` so they can be used from any thread, including
/// callbacks that run off the main actor.
extension Logger {
    private nonisolated static let subsystem = Bundle.main.bundleIdentifier ?? "Cwitch"

    /// App lifecycle, such as quitting a duplicate copy.
    nonisolated static let app = Logger(subsystem: subsystem, category: "App")
    /// Loading the configuration file.
    nonisolated static let configuration = Logger(subsystem: subsystem, category: "Configuration")
    /// Running hook scripts.
    nonisolated static let hooks = Logger(subsystem: subsystem, category: "Hooks")
    /// Starting and stopping environment processes.
    nonisolated static let processes = Logger(subsystem: subsystem, category: "Processes")
    /// The server that receives commands from the `cwitch` tool.
    nonisolated static let commandServer = Logger(subsystem: subsystem, category: "CommandServer")
}
