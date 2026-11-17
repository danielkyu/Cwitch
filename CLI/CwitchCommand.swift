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
        subcommands: [Load.self, Unload.self, Reset.self, Function.self]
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

    struct Function: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "fn",
            abstract: "Run a function from ~/.cwitch/config.yaml.",
            discussion: """
                The function's command runs in zsh, in the current directory, with the \
                remaining arguments available as $@ ($1, $2, …) and the active \
                environment's vars set. Its output and exit status are cwitch's.
                """
        )

        @Argument(help: "The name of the function to run.")
        var name: String

        @Argument(parsing: .captureForPassthrough, help: "Arguments passed to the function.")
        var arguments: [String] = []

        func run() async throws {
            let response = try await request(.function(name: name))
            guard case .function(let command, let variables) = response else {
                try report(response)
                return
            }
            for (variable, value) in variables {
                setenv(variable, value, 1)
            }
            try runShellCommand(command, name: name, arguments: arguments)
        }
    }
}

/// Sends `command` to the app, prints the result, and exits with status 1 on failure.
private func perform(_ command: CommandRequest.Command) async throws {
    try report(await request(command))
}

/// Sends `command` to the app and returns its response. If the app can't be
/// reached, prints why and exits with status 1.
private func request(_ command: CommandRequest.Command) async throws -> CommandResponse {
    do {
        return try await send(CommandRequest(command: command))
    } catch {
        printError("cwitch: \(error.localizedDescription)")
        throw ExitCode.failure
    }
}

/// Prints `response`, exiting with status 1 if it's a failure.
private func report(_ response: CommandResponse) throws {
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
    case .function:
        printError("cwitch: Cwitch sent an unexpected response.")
        throw ExitCode.failure
    }
}

/// Replaces this process with `zsh -c <command> <name> <arguments…>`, so the
/// command runs in the current directory and terminal, gets stdin, Control-C and
/// cwitch's environment variables directly, and its exit status becomes cwitch's.
///
/// Inside the command, `$0` is `name` and `$@` is `arguments`.
private func runShellCommand(_ command: String, name: String, arguments: [String]) throws -> Never {
    let argv = ["zsh", "-c", command, name] + arguments
    var cArguments: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) } + [nil]
    execv("/bin/zsh", &cArguments)

    // `execv` only returns if it failed.
    let reason = String(cString: strerror(errno))
    printError("cwitch: Couldn't run the function “\(name)”: \(reason)")
    throw ExitCode.failure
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
