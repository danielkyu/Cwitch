//
//  CommandServer.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit
import CwitchIPC
import Foundation
import Network
import OSLog

/// Listens on `~/.cwitch/cwitch.sock` for commands from the `cwitch` tool.
///
/// Each connection carries one ``CommandRequest`` and gets one ``CommandResponse``
/// back once the command has finished. The socket is readable and writable only
/// by the current user.
final class CommandServer {
    private let handler: CommandHandler
    private var listener: NWListener?

    init(handler: CommandHandler) {
        self.handler = handler

        // Remove the socket on quit, so `cwitch` never finds a socket with no app behind it.
        // The observer lives as long as the app, so it's never removed.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stop()
            }
        }
    }

    /// Starts listening. Failures are logged; the app works without the CLI.
    func start() {
        let path = CwitchIPC.socketPath

        // Remove a socket left behind by a previous run; binding fails if it exists.
        try? FileManager.default.createDirectory(
            at: URL(filePath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = unlink(path)

        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: path)
            let listener = try NWListener(using: parameters)

            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    self?.accept(connection)
                }
            }
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    // Only the current user may connect.
                    _ = chmod(path, 0o600)
                    Logger.commandServer.info("Listening on \(path, privacy: .public)")
                case .failed(let error):
                    Logger.commandServer.error("Command server failed: \(error.localizedDescription, privacy: .public)")
                default:
                    break
                }
            }

            listener.start(queue: .main)
            self.listener = listener
        } catch {
            Logger.commandServer.error("Couldn't start command server: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Stops listening and removes the socket file.
    func stop() {
        guard let listener else { return }
        listener.cancel()
        self.listener = nil
        _ = unlink(CwitchIPC.socketPath)
        Logger.commandServer.info("Stopped listening")
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        Task {
            // Closing after the reply has been handed off lets it finish sending first.
            defer { connection.cancel() }
            do {
                let response: CommandResponse
                do {
                    let request = try await connection.receiveMessage(CommandRequest.self)
                    response = await handler.handle(request)
                } catch is DecodingError {
                    // Most likely a `cwitch` from a different version of the app.
                    response = CommandHandler.incompatibleVersionResponse
                }
                try await connection.sendMessage(response)
            } catch {
                Logger.commandServer.error("Command connection failed: \(String(describing: error), privacy: .public)")
            }
        }
    }
}
