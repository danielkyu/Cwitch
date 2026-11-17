//
//  HostApp.swift
//  CwitchCLI
//
//  Created by Daniel on 11/16/26.
//

import Foundation

/// The Cwitch app this tool is embedded in, at `Cwitch.app/Contents/Helpers/cwitch`.
enum HostApp {
    /// Why the app couldn't be opened.
    enum OpenError: Error, LocalizedError {
        /// This copy of the tool isn't inside an app, e.g. a development build.
        case notEmbedded
        /// `open` failed.
        case openFailed(status: Int32)

        var errorDescription: String? {
            switch self {
            case .notEmbedded:
                "Cwitch isn't running. Open Cwitch and try again."
            case .openFailed(let status):
                "Cwitch isn't running and couldn't be opened (open exited with status \(status))."
            }
        }
    }

    /// The tool's version, which is the app's version (they share `MARKETING_VERSION`).
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    /// The app bundle containing this tool, found by resolving the
    /// `/usr/local/bin/cwitch` link to the real executable.
    static var bundleURL: URL? {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        // …/Cwitch.app/Contents/Helpers/cwitch → …/Cwitch.app
        let app = executable
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }

    /// Opens the app in the background, without bringing it to the front.
    static func open() throws(OpenError) {
        guard let bundleURL else { throw .notEmbedded }

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-g", bundleURL.path(percentEncoded: false)]
        do {
            try process.run()
        } catch {
            throw .openFailed(status: -1)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw .openFailed(status: process.terminationStatus) }
    }
}
