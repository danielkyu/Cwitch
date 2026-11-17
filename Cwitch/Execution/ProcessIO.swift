//
//  ProcessIO.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation

/// Helpers for launching shell commands and observing them, shared by
/// ``HookRunner`` and ``ProcessSupervisor``.
///
/// These are `nonisolated` because the handlers they install are called on
/// background threads, so they mustn't inherit the app's main-actor isolation.
nonisolated enum ProcessIO {
    /// Returns a process that runs `/bin/zsh -l` with `arguments`, starting in the home folder.
    ///
    /// A login shell (`-l`) gives commands the same `PATH` as Terminal, including tools
    /// installed with Homebrew; apps launched from Finder otherwise get a minimal `PATH`.
    /// Foundation starts each child in its own process group, which lets
    /// ``signal(_:to:)`` reach anything the command spawns.
    ///
    /// - Parameter variables: Environment variables to add to (or override in) Cwitch's own.
    static func loginShellProcess(arguments: [String], variables: [String: String] = [:]) -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-l"] + arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        if !variables.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(variables) { _, new in new }
        }
        return process
    }

    /// Returns a stream of the data read from `handle`, which ends at end-of-file.
    static func chunks(from handle: FileHandle) -> AsyncStream<Data> {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
        handle.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(data)
            }
        }
        return stream
    }

    /// Returns a stream that ends when `process` exits. Must be called before the process starts.
    static func termination(of process: Process) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        process.terminationHandler = { _ in continuation.finish() }
        return stream
    }

    /// Sends `signal` to `process`'s whole process group, falling back to just the
    /// process if it doesn't lead a group of its own.
    static func signal(_ signal: Int32, to process: Process) {
        Self.signal(signal, toGroupOf: process.processIdentifier)
    }

    /// Sends `signal` to the process group led by `processID`, falling back to just
    /// the process if it doesn't lead a group of its own.
    static func signal(_ signal: Int32, toGroupOf processID: pid_t) {
        guard processID > 0 else { return }
        if kill(-processID, signal) != 0 {
            kill(processID, signal)
        }
    }

    /// Whether a process with this ID exists.
    static func isRunning(_ processID: pid_t) -> Bool {
        kill(processID, 0) == 0 || errno == EPERM
    }

    /// Blocks the current thread until `condition` is true or `timeout` seconds
    /// pass, and returns whether `condition` became true. For use only where
    /// waiting asynchronously isn't possible, such as during launch or quit.
    static func wait(timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while !condition() {
            guard Date.now < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return true
    }

    /// A short, human-readable description of how a finished process ended.
    static func exitDescription(of process: Process) -> String {
        switch process.terminationReason {
        case .uncaughtSignal:
            String(localized: "was terminated by signal \(Int(process.terminationStatus))")
        default:
            String(localized: "exited with status \(Int(process.terminationStatus))")
        }
    }
}

/// A specific process: its ID plus the moment it started. Process IDs are reused
/// once a process exits, but the pair never is, so this can safely identify a
/// process recorded earlier, even by a previous run of Cwitch.
nonisolated struct ProcessIdentity: Codable, Equatable, Sendable {
    let processID: pid_t
    let startSeconds: Int
    let startMicroseconds: Int32

    /// The identity of the running process with `processID`, or `nil` if there's none.
    static func of(_ processID: pid_t) -> ProcessIdentity? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var request: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processID]
        guard sysctl(&request, u_int(request.count), &info, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        let start = info.kp_proc.p_starttime
        return ProcessIdentity(processID: processID, startSeconds: start.tv_sec, startMicroseconds: start.tv_usec)
    }

    /// Whether this exact process is still running.
    var isRunning: Bool {
        Self.of(processID) == self
    }
}
