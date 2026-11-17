//
//  ConsoleLog.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Observation

/// The transcript shown in the Console window: everything hooks and processes
/// have printed, plus the commands, input and exit statuses around it.
@Observable
final class ConsoleLog {
    /// One item in the transcript.
    nonisolated struct Entry: Identifiable, Sendable {
        nonisolated enum Kind: Sendable {
            /// A hook or process being started or stopped.
            case command
            /// Text printed to stdout or stderr.
            case output
            /// A line the user sent to a hook.
            case input
            /// A hook finishing, or a process stopping, as expected.
            case success
            /// A hook or process failing.
            case failure
        }

        let id = UUID()
        let kind: Kind
        /// The name of the process this entry belongs to, or `nil` for hooks.
        let source: String?
        var text: String
    }

    /// The maximum number of entries kept; the oldest are dropped first.
    private static let maximumEntries = 2_000
    /// The maximum length of one entry's text; the oldest text is dropped first.
    /// Long-running processes can print indefinitely, so both limits bound memory use.
    private static let maximumEntryLength = 200_000

    /// The transcript, oldest first.
    private(set) var entries: [Entry] = []

    /// Adds an entry to the transcript.
    func append(_ kind: Entry.Kind, _ text: String, source: String? = nil) {
        entries.append(Entry(kind: kind, source: source, text: text))
        if entries.count > Self.maximumEntries {
            entries.removeFirst(entries.count - Self.maximumEntries)
        }
    }

    /// Adds output, continuing the last entry if it was output from the same source.
    func appendOutput(_ text: String, source: String? = nil) {
        guard let last = entries.indices.last,
              entries[last].kind == .output,
              entries[last].source == source
        else {
            append(.output, text, source: source)
            return
        }

        entries[last].text += text
        if entries[last].text.count > Self.maximumEntryLength {
            entries[last].text = String(entries[last].text.suffix(Self.maximumEntryLength))
        }
    }

    /// Removes everything from the transcript.
    func clear() {
        entries.removeAll()
    }
}
