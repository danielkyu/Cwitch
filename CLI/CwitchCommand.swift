//
//  CwitchCommand.swift
//  CwitchCLI
//
//  Created by Daniel on 11/16/26.
//

import ArgumentParser
import CwitchIPC
import Foundation

/// The `cwitch` command: controls the running Cwitch app from the command line.
@main
struct CwitchCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cwitch",
        abstract: "Switch Cwitch environments from the command line.",
        discussion: """
            Opens Cwitch if it isn't running. Script and process output appears in \
            Cwitch's Console window.
            """,
        version: HostApp.version,
        subcommands: [Load.self, Unload.self, Reset.self]
    )
}

extension CwitchCommand {
    struct Load: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Load an environment, unloading the active one first."
        )

        @Argument(help: "The name of the environment to load, as written in ~/.cwitch/config.yaml.")
        var environment: String

        func run() async throws {
            try await perform(.load(environment: environment))
        }
    }

    struct Unload: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Unload the active environment."
        )

        func run() async throws {
            try await perform(.unload)
        }
    }

    struct Reset: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Unload the active environment and reload ~/.cwitch/config.yaml."
        )

        func run() async throws {
            try await perform(.reset)
        }
    }
}

/// Sends `command` to the app, prints the result, and exits with status 1 on failure.
private func perform(_ command: CommandRequest.Command) async throws {
    let response: CommandResponse
    do {
        response = try await send(CommandRequest(command: command))
    } catch {
        printError("cwitch: \(error.localizedDescription)")
        throw ExitCode.failure
    }

    switch response {
    case .success(let message):
        print(message)
    case .failure(let title, let message, let details):
        printError("cwitch: \(title)")
        printError(message)
        if let details, !details.isEmpty {
            printError("")
            printError(details)
        }
        throw ExitCode.failure
    }
}

/// Sends `request`, opening Cwitch first if it isn't running.
private func send(_ request: CommandRequest) async throws -> CommandResponse {
    let client = CwitchClient()
    do {
        return try await client.send(request)
    } catch CwitchClient.ConnectionError.appNotRunning {
        // Fall through to open the app and retry.
    }

    try HostApp.open()

    // Give the app up to 10 seconds to start listening. Retrying is safe: a request
    // is only ever sent once a connection has been established.
    for _ in 0..<40 {
        try await Task.sleep(for: .milliseconds(250))
        do {
            return try await client.send(request)
        } catch CwitchClient.ConnectionError.appNotRunning {
            continue
        }
    }
    throw CwitchClient.ConnectionError.appNotRunning
}

/// Writes `message` and a newline to standard error.
private func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}
