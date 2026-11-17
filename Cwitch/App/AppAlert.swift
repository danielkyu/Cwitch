//
//  AppAlert.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit

/// Shows messages and errors to the user in a standard macOS alert.
enum AppAlert {
    /// Shows an alert and waits for the user to dismiss it.
    ///
    /// - Parameters:
    ///   - title: A short summary.
    ///   - message: A longer explanation.
    ///   - details: Optional text, such as a script's output, shown in a scrollable
    ///     monospaced box below the message.
    ///   - style: `.warning` (the default) for errors, `.informational` otherwise.
    static func present(
        title: String,
        message: String,
        details: String? = nil,
        style: NSAlert.Style = .warning
    ) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = message

        if let details = details?.trimmingCharacters(in: .whitespacesAndNewlines), !details.isEmpty {
            alert.accessoryView = makeDetailsView(details)
        }

        // As a menu bar app, Cwitch is never frontmost on its own; activate it so
        // the alert appears in front of other windows.
        NSApplication.shared.activate()
        alert.runModal()
    }

    private static func makeDetailsView(_ text: String) -> NSView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 480, height: 200)
        scrollView.borderType = .bezelBorder

        if let textView = scrollView.documentView as? NSTextView {
            textView.string = text
            textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            textView.isEditable = false
            textView.isSelectable = true
        }
        return scrollView
    }
}
