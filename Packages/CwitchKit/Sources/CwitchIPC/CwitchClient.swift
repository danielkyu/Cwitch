//
//  CwitchClient.swift
//  CwitchIPC
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Network

/// Sends commands to the running Cwitch app.
public struct CwitchClient: Sendable {
    /// Why a command couldn't be delivered.
    public enum ConnectionError: Error, LocalizedError, Sendable {
        /// Nothing is listening on the socket, usually because the app isn't running.
        case appNotRunning
        /// The app's reply couldn't be understood, because the tool and app versions differ.
        case incompatibleApp
        /// The connection failed after it was established.
        case failed(description: String)

        public var errorDescription: String? {
            switch self {
            case .appNotRunning:
                "Cwitch isn't running. Open Cwitch and try again."
            case .incompatibleApp:
                "This version of cwitch doesn't match the Cwitch app. Reinstall it by choosing Install Command Line Tool… from the Cwitch menu."
            case .failed(let description):
                "Couldn't communicate with Cwitch: \(description)"
            }
        }
    }

    private let socketPath: String

    public init(socketPath: String = CwitchIPC.socketPath) {
        self.socketPath = socketPath
    }

    /// Sends `request` and waits for the app's response, which arrives once the
    /// command has finished (including any hooks it runs).
    public func send(_ request: CommandRequest) async throws(ConnectionError) -> CommandResponse {
        let connection = NWConnection(to: .unix(path: socketPath), using: .tcp)
        defer { connection.cancel() }

        do {
            try await connection.startAndWaitUntilReady(on: .global(qos: .userInitiated))
        } catch {
            throw .appNotRunning
        }

        do {
            try await connection.sendMessage(request)
            return try await connection.receiveMessage(CommandResponse.self)
        } catch is DecodingError {
            throw .incompatibleApp
        } catch {
            throw .failed(description: String(describing: error))
        }
    }
}
