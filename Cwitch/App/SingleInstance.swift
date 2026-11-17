//
//  SingleInstance.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit
import OSLog

/// Ensures only one copy of Cwitch runs at a time.
///
/// Two copies would each keep their own active environment, overlay and
/// processes, and compete for the command socket. This matters because copies
/// can be started from several places: login, Finder, Xcode, and `cwitch`.
///
/// - **Release builds:** the copy that started first stays in charge; a later
///   copy quits immediately.
/// - **Debug builds** (running from Xcode): the new copy asks any other copy to
///   quit, so you don't have to quit the installed app before each run.
enum SingleInstance {
    /// How long a Debug build waits for other copies to finish quitting. Quitting
    /// stops their processes, which can take a few seconds.
    private static let quitTimeout: TimeInterval = 10

    /// Makes sure this is the only running copy of Cwitch, quitting either this
    /// copy or the others as described above.
    ///
    /// Call this before creating anything that touches shared state (the config
    /// file, the command socket, hooks or processes).
    static func ensureOnlyCopy() {
        let others = otherCopies()
        guard !others.isEmpty else { return }

        #if DEBUG
        quitOtherCopies(others)
        #else
        quitThisCopyIfAnotherStartedFirst(others)
        #endif
    }

    /// Every other running copy of Cwitch, wherever it was launched from.
    private static func otherCopies() -> [NSRunningApplication] {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return [] }
        let current = NSRunningApplication.current.processIdentifier
        return NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { $0.processIdentifier != current && !$0.isTerminated }
    }

    // MARK: - Release

    private static func quitThisCopyIfAnotherStartedFirst(_ others: [NSRunningApplication]) {
        let current = NSRunningApplication.current
        guard let earlierCopy = others.first(where: { launchedBefore($0, current) }) else { return }

        let path = location(of: earlierCopy)
        Logger.app.notice("Cwitch is already running (process \(earlierCopy.processIdentifier), from \(path, privacy: .public)). Quitting this copy.")
        exit(EXIT_SUCCESS)
    }

    /// Whether `first` was launched before `second`. Process IDs break ties, so
    /// if two copies start at the same moment exactly one of them keeps running.
    private static func launchedBefore(_ first: NSRunningApplication, _ second: NSRunningApplication) -> Bool {
        if let firstDate = first.launchDate, let secondDate = second.launchDate, firstDate != secondDate {
            return firstDate < secondDate
        }
        return first.processIdentifier < second.processIdentifier
    }

    // MARK: - Debug

    /// Asks each other copy to quit normally, the same as choosing Quit from its
    /// menu, so its cleanup runs (its processes are stopped and its socket removed),
    /// then waits for them to exit. If one won't quit, this copy quits instead,
    /// so there's never more than one.
    private static func quitOtherCopies(_ others: [NSRunningApplication]) {
        for other in others {
            let path = location(of: other)
            Logger.app.notice("Quitting the other copy of Cwitch (process \(other.processIdentifier), from \(path, privacy: .public)).")
            other.terminate()
        }

        // `isTerminated` only updates as the run loop runs, which it doesn't yet during
        // launch, so check directly whether each process still exists.
        let processIDs = others.map(\.processIdentifier)
        let allQuit = ProcessIO.wait(timeout: quitTimeout) {
            !processIDs.contains(where: ProcessIO.isRunning)
        }

        guard allQuit else {
            let seconds = Int(quitTimeout)
            Logger.app.error("Another copy of Cwitch didn't quit within \(seconds) seconds. Quitting this copy instead.")
            exit(EXIT_FAILURE)
        }
    }

    // MARK: - Helpers

    private static func location(of app: NSRunningApplication) -> String {
        app.bundleURL?.path(percentEncoded: false) ?? "an unknown location"
    }
}
