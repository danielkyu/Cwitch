//
//  TerminationSignals.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit

/// Turns termination signals into a normal Quit, so Cwitch's cleanup (stopping
/// processes, removing the command socket) runs.
///
/// By default these signals end the app immediately, skipping that cleanup:
/// SIGTERM (from `kill`, logging out or shutting down), SIGINT (Control-C when
/// run from Terminal) and SIGHUP. SIGKILL, which Xcode's Stop button sends,
/// can't be intercepted; ``ProcessSupervisor/stopLeftoverProcesses()`` handles
/// that case on the next launch.
enum TerminationSignals {
    /// Keeps the signal sources alive for the life of the app.
    private static var sources: [any DispatchSourceSignal] = []

    /// Starts handling SIGTERM, SIGINT and SIGHUP. Call once at launch.
    static func quitNormallyOnSignal() {
        for signalNumber in [SIGTERM, SIGINT, SIGHUP] {
            // Ignore the signal's default action so only the dispatch source sees it.
            signal(signalNumber, SIG_IGN)

            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    NSApplication.shared.terminate(nil)
                }
            }
            source.resume()
            sources.append(source)
        }
    }
}
