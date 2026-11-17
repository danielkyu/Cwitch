//
//  HookRunner.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Observation
import OSLog

/// Runs the scripts listed in an environment's `hooks`, streaming their output to
/// the Console window and forwarding input typed there to them.
@Observable
final class HookRunner {
    /// A hook that couldn't be started or didn't exit with status 0.
    nonisolated struct Failure: Error, Sendable {
        /// The script's path as written in the config.
        let path: String
        /// What happened, e.g. "exited with status 1".
        let reasonDescription: String
        /// Everything the script printed to stdout and stderr.
        let output: String
    }

    /// Whether a hook is currently running and can be sent input.
    var isAcceptingInput: Bool { standardInput != nil }

    /// The write end of the running hook's standard input, if a hook is running.
    private var standardInput: FileHandle?

    /// Where hook output is recorded.
    @ObservationIgnored private let console: ConsoleLog

    init(console: ConsoleLog) {
        self.console = console
    }

    /// Runs each script in `paths` in order, stopping at the first failure.
    ///
    /// - Parameter variables: Environment variables to give each script.
    func runAll(_ paths: [String], variables: [String: String]) async throws(Failure) {
        for path in paths {
            try await run(path, variables: variables)
        }
    }

    /// Runs the script at `path` (which may begin with `~`) and waits for it to finish.
    ///
    /// - Parameter variables: Environment variables to give the script.
    /// - Throws: A ``Failure`` if the script can't be started or doesn't exit with status 0.
    func run(_ path: String, variables: [String: String]) async throws(Failure) {
        let expandedPath = (path as NSString).expandingTildeInPath

        // `exec "$0"` replaces the shell with the script. Passing the path as `$0`
        // (rather than splicing it into the command) avoids any quoting problems.
        let process = ProcessIO.loginShellProcess(arguments: ["-c", #"exec "$0""#, expandedPath], variables: variables)

        // A single pipe for both output streams keeps them interleaved as printed.
        let outputPipe = Pipe()
        let inputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        process.standardInput = inputPipe
        // Writing input after the script has exited should fail with an error,
        // not deliver SIGPIPE (which would terminate Cwitch).
        _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let outputChunks = ProcessIO.chunks(from: outputPipe.fileHandleForReading)
        let termination = ProcessIO.termination(of: process)

        console.append(.command, "$ \(path)")
        Logger.hooks.info("Running \(expandedPath, privacy: .public)")
        do {
            try process.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            throw failed(path, reason: String(localized: "couldn't be started: \(error.localizedDescription)"), output: "")
        }

        standardInput = inputPipe.fileHandleForWriting
        defer {
            standardInput = nil
            try? inputPipe.fileHandleForWriting.close()
        }

        // Stream output until the script closes it, then wait for it to exit.
        var output = Data()
        for await chunk in outputChunks {
            output.append(chunk)
            console.appendOutput(String(decoding: chunk, as: UTF8.self))
        }
        for await _ in termination {}

        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw failed(path, reason: ProcessIO.exitDescription(of: process), output: String(decoding: output, as: UTF8.self))
        }
        console.append(.success, String(localized: "Finished"))
        Logger.hooks.info("Finished \(expandedPath, privacy: .public)")
    }

    /// Sends `line`, followed by a newline, to the running hook's standard input.
    func send(_ line: String) {
        guard let standardInput else { return }
        // Echo the input, since there's no terminal to do it.
        console.append(.input, line)
        do {
            try standardInput.write(contentsOf: Data((line + "\n").utf8))
        } catch {
            console.append(.failure, String(localized: "Couldn't send input: \(error.localizedDescription)"))
        }
    }

    /// Records a failure in the Console and the log, and returns it to throw.
    private func failed(_ path: String, reason: String, output: String) -> Failure {
        console.append(.failure, String(localized: "Failed: hook \(reason)"))
        Logger.hooks.error("\(path, privacy: .public) \(reason, privacy: .public)")
        return Failure(path: path, reasonDescription: reason, output: output)
    }
}
