//
//  ProcessSupervisor.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit
import OSLog

/// Starts an environment's long-running processes and stops them when it's unloaded.
///
/// Each process runs as `zsh -l -c <command>`, so commands use shell syntax and
/// get the same `PATH` as Terminal. Their output goes to the Console window,
/// labeled with the process's name. Processes are also stopped when Cwitch quits,
/// and any left behind by a run that couldn't clean up are stopped at the next launch.
final class ProcessSupervisor {
    /// A process that couldn't be started, or that exited while it should have been running.
    nonisolated struct Failure: Error, Sendable {
        /// The process's name from the config.
        let name: String
        /// What happened, e.g. "exited with status 1".
        let reasonDescription: String
        /// The most recent output from the process.
        let output: String
    }

    /// A process that exited by itself while its environment was active.
    struct UnexpectedExit {
        let environment: String
        let failure: Failure

        var title: String {
            String(localized: "“\(failure.name)” stopped unexpectedly")
        }

        var message: String {
            String(localized: "The process “\(failure.name)” for “\(environment)” \(failure.reasonDescription).\n\n“\(environment)” is still the active environment. To start the process again, choose Unload and then select “\(environment)”.")
        }
    }

    /// How long a process has to exit after SIGTERM before it's sent SIGKILL.
    static let stopTimeout: Duration = .seconds(5)

    /// Called when a process exits while it should still be running.
    var onUnexpectedExit: ((UnexpectedExit) -> Void)?

    /// A running process and what's needed to report on it.
    private final class ManagedProcess {
        /// The output kept for error reports, which is limited to the most recent text.
        private static let maximumOutputLength = 20_000

        let environment: String
        let name: String
        let process: Process
        /// Identifies the process in the ``ProcessLedger``; `nil` if it couldn't be read.
        let identity: ProcessIdentity?
        /// Set once Cwitch has asked the process to stop, so its exit isn't treated as unexpected.
        var isStopping = false
        private(set) var recentOutput = ""

        init(environment: String, name: String, process: Process) {
            self.environment = environment
            self.name = name
            self.process = process
            self.identity = ProcessIdentity.of(process.processIdentifier)
        }

        func record(_ text: String) {
            recentOutput += text
            if recentOutput.count > Self.maximumOutputLength {
                recentOutput = String(recentOutput.suffix(Self.maximumOutputLength))
            }
        }
    }

    /// Running processes, in the order they were started.
    private var running: [ManagedProcess] = []

    private let console: ConsoleLog

    /// The on-disk record of ``running``, used to clean up after a run that couldn't.
    private let ledger: ProcessLedger

    init(console: ConsoleLog, ledger: ProcessLedger = ProcessLedger()) {
        self.console = console
        self.ledger = ledger

        // Never leave processes behind when Cwitch quits.
        // The observer lives as long as the app, so it's never removed.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopAllBeforeQuitting()
            }
        }
    }

    /// Starts each process in order.
    ///
    /// - Parameter variables: Environment variables to give each process.
    /// - Throws: A ``Failure`` if a process can't be started. Any processes already
    ///   started by this call are stopped first.
    func start(
        _ descriptors: [AppConfig.Environment.ProcessDescriptor],
        variables: [String: String],
        for environment: String
    ) async throws(Failure) {
        for descriptor in descriptors {
            do throws(Failure) {
                try launch(descriptor, variables: variables, for: environment)
            } catch {
                await stopAll()
                throw error
            }
        }
    }

    /// Stops every running process, most recently started first. Each is sent
    /// SIGTERM, then SIGKILL if it hasn't exited within ``stopTimeout``.
    func stopAll() async {
        while let managed = running.popLast() {
            await stop(managed)
            saveLedger()
        }
    }

    /// Stops any processes recorded by a previous run of Cwitch that are still
    /// running. That happens when Cwitch exits without its normal cleanup: a crash,
    /// a force-quit, or Xcode's Stop button.
    ///
    /// Call once at launch, before starting any processes. Blocks until the
    /// processes exit (SIGTERM, then SIGKILL after ``stopTimeout``).
    func stopLeftoverProcesses() {
        let leftovers = ledger.read().filter(\.identity.isRunning)
        ledger.write([])
        guard !leftovers.isEmpty else { return }

        for entry in leftovers.reversed() {
            let processID = entry.identity.processID
            Logger.processes.notice("Stopping \(entry.name, privacy: .public) (process \(processID)), left running by a previous run of Cwitch")
            console.append(.command, String(localized: "Stopping a copy left running by a previous run of Cwitch (SIGTERM)"), source: entry.name)
            ProcessIO.signal(SIGTERM, toGroupOf: processID)
        }

        let timeout = Double(Self.stopTimeout.components.seconds)
        let stopped = ProcessIO.wait(timeout: timeout) { !leftovers.contains(where: \.identity.isRunning) }
        guard !stopped else { return }

        for entry in leftovers where entry.identity.isRunning {
            console.append(.failure, String(localized: "Still running after SIGTERM; sending SIGKILL"), source: entry.name)
            ProcessIO.signal(SIGKILL, toGroupOf: entry.identity.processID)
        }
    }

    // MARK: - Starting

    private func launch(
        _ descriptor: AppConfig.Environment.ProcessDescriptor,
        variables: [String: String],
        for environment: String
    ) throws(Failure) {
        let name = descriptor.name
        let process = ProcessIO.loginShellProcess(arguments: ["-c", descriptor.command], variables: variables)
        process.standardInput = FileHandle.nullDevice

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        let outputChunks = ProcessIO.chunks(from: outputPipe.fileHandleForReading)
        let termination = ProcessIO.termination(of: process)

        console.append(.command, "$ \(descriptor.command)", source: name)
        Logger.processes.info("Starting \(name, privacy: .public)")
        do {
            try process.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            let reason = String(localized: "couldn't be started: \(error.localizedDescription)")
            console.append(.failure, String(localized: "Failed: process \(reason)"), source: name)
            Logger.processes.error("\(name, privacy: .public) \(reason, privacy: .public)")
            throw Failure(name: name, reasonDescription: reason, output: "")
        }

        let managed = ManagedProcess(environment: environment, name: name, process: process)
        running.append(managed)
        saveLedger()

        Task {
            for await chunk in outputChunks {
                let text = String(decoding: chunk, as: UTF8.self)
                managed.record(text)
                console.appendOutput(text, source: name)
            }
        }
        Task {
            for await _ in termination {}
            processDidExit(managed)
        }
    }

    private func processDidExit(_ managed: ManagedProcess) {
        let reason = ProcessIO.exitDescription(of: managed.process)

        guard !managed.isStopping else {
            console.append(.success, String(localized: "Stopped"), source: managed.name)
            Logger.processes.info("Stopped \(managed.name, privacy: .public)")
            return
        }

        running.removeAll { $0 === managed }
        saveLedger()
        console.append(.failure, String(localized: "Failed: process \(reason)"), source: managed.name)
        Logger.processes.error("\(managed.name, privacy: .public) \(reason, privacy: .public) unexpectedly")
        onUnexpectedExit?(UnexpectedExit(
            environment: managed.environment,
            failure: Failure(name: managed.name, reasonDescription: reason, output: managed.recentOutput)
        ))
    }

    // MARK: - Stopping

    private func stop(_ managed: ManagedProcess) async {
        managed.isStopping = true
        guard managed.process.isRunning else { return }

        console.append(.command, String(localized: "Stopping (SIGTERM)"), source: managed.name)
        ProcessIO.signal(SIGTERM, to: managed.process)
        if await waitForExit(of: managed.process, timeout: Self.stopTimeout) { return }

        console.append(.failure, String(localized: "Still running after SIGTERM; sending SIGKILL"), source: managed.name)
        ProcessIO.signal(SIGKILL, to: managed.process)
        _ = await waitForExit(of: managed.process, timeout: .seconds(2))
    }

    /// Waits until `process` exits or `timeout` passes, and returns whether it exited.
    private func waitForExit(of process: Process, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    /// Stops every process synchronously, since the app is about to exit and can't
    /// wait for asynchronous work. Signals go out in reverse start order.
    private func stopAllBeforeQuitting() {
        let processes = running.reversed().map(\.process)
        running.forEach { $0.isStopping = true }
        guard !processes.isEmpty else { return }

        for process in processes where process.isRunning {
            ProcessIO.signal(SIGTERM, to: process)
        }
        let stopped = ProcessIO.wait(timeout: 3) { !processes.contains(where: \.isRunning) }
        if !stopped {
            for process in processes where process.isRunning {
                ProcessIO.signal(SIGKILL, to: process)
            }
        }

        // Anything still running stays in the record, to be stopped at the next launch.
        running.removeAll { !$0.process.isRunning }
        saveLedger()
    }

    /// Writes ``running`` to the ``ProcessLedger``.
    private func saveLedger() {
        ledger.write(running.compactMap { managed in
            managed.identity.map { ProcessLedger.Entry(name: managed.name, identity: $0) }
        })
    }
}
