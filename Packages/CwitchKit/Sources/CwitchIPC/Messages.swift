//
//  Messages.swift
//  CwitchIPC
//
//  Created by Daniel on 11/16/26.
//

import Foundation

/// Where the Cwitch app listens for commands from the `cwitch` tool.
public enum CwitchIPC {
    /// The version of the request/response format. Increment it whenever
    /// ``CommandRequest`` or ``CommandResponse`` changes incompatibly, so a
    /// mismatched tool and app report a clear error instead of misbehaving.
    ///
    /// Adding a new command isn't incompatible: an older app that receives it
    /// can't decode the request, and already replies that the versions don't match.
    public static let protocolVersion = 2

    /// The Unix domain socket the app listens on: `~/.cwitch/cwitch.sock`.
    public static var socketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".cwitch/cwitch.sock", directoryHint: .notDirectory)
            .path(percentEncoded: false)
    }
}

/// A command sent from the `cwitch` tool to the app.
public struct CommandRequest: Codable, Equatable, Sendable {
    public enum Command: Codable, Equatable, Sendable {
        /// Switch to the named environment, unloading the active one first.
        case load(environment: String)
        /// Unload the active environment.
        case unload
        /// Unload the active environment, then reload the configuration file from disk.
        case reset
        /// Look up the named function in the configuration file. The tool runs it
        /// itself, so it runs in the user's terminal and current directory.
        case function(name: String)
    }

    /// The ``CwitchIPC/protocolVersion`` the sender was built with.
    public var protocolVersion: Int
    public var command: Command

    public init(command: Command, protocolVersion: Int = CwitchIPC.protocolVersion) {
        self.protocolVersion = protocolVersion
        self.command = command
    }
}

/// The app's reply to a ``CommandRequest``.
public enum CommandResponse: Codable, Equatable, Sendable {
    /// The command succeeded.
    case success(message: String)
    /// The function requested with ``CommandRequest/Command/function(name:)``: its
    /// command, and the active environment's variables to run it with.
    case function(command: String, variables: [String: String])
    /// The command failed. `details` holds supporting output, such as what a failed script printed.
    case failure(title: String, message: String, details: String?)
}
