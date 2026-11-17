//
//  CommandLineToolInstaller.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import AppKit

/// Installs the `cwitch` tool by linking `/usr/local/bin/cwitch` to the copy
/// embedded in this app, so the tool always matches the app and updates with it.
enum CommandLineToolInstaller {
    /// Why installation failed.
    enum InstallError: Error, LocalizedError {
        /// The tool isn't in the app bundle, which means the app wasn't built correctly.
        case toolMissing(path: String)
        /// The privileged install command failed.
        case failed(message: String)
        /// The user cancelled the administrator password prompt.
        case cancelled

        var errorDescription: String? {
            switch self {
            case .toolMissing(let path):
                String(localized: "The command-line tool wasn't found at “\(path)”.")
            case .failed(let message):
                message
            case .cancelled:
                String(localized: "Installation was cancelled.")
            }
        }
    }

    /// Where the link is installed. `/usr/local/bin` is on the default `PATH`.
    static let linkURL = URL(filePath: "/usr/local/bin/cwitch")

    /// The tool inside this app.
    static var toolURL: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Helpers/cwitch", directoryHint: .notDirectory)
    }

    /// Creates or replaces the link, asking for an administrator password if
    /// `/usr/local/bin` isn't writable by the current user.
    static func install() throws(InstallError) {
        let tool = toolURL.path(percentEncoded: false)
        guard FileManager.default.isExecutableFile(atPath: tool) else {
            throw .toolMissing(path: tool)
        }

        do {
            try installWithoutPrivileges()
        } catch {
            try installWithAdministratorPrivileges()
        }
    }

    private static func installWithoutPrivileges() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: linkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? fileManager.attributesOfItem(atPath: linkURL.path(percentEncoded: false))) != nil {
            try fileManager.removeItem(at: linkURL)
        }
        try fileManager.createSymbolicLink(at: linkURL, withDestinationURL: toolURL)
    }

    /// Runs `mkdir` and `ln` as root via macOS's standard administrator prompt.
    private static func installWithAdministratorPrivileges() throws(InstallError) {
        let directory = shellQuoted(linkURL.deletingLastPathComponent().path(percentEncoded: false))
        let tool = shellQuoted(toolURL.path(percentEncoded: false))
        let link = shellQuoted(linkURL.path(percentEncoded: false))
        let command = "/bin/mkdir -p \(directory) && /bin/ln -sfh \(tool) \(link)"
        let source = "do shell script \(appleScriptQuoted(command)) with administrator privileges"

        var errorInfo: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        guard let errorInfo else { return }

        // -128 is AppleScript's "User canceled." error.
        if errorInfo[NSAppleScript.errorNumber] as? Int == -128 {
            throw .cancelled
        }
        let message = errorInfo[NSAppleScript.errorMessage] as? String
        throw .failed(message: message ?? String(localized: "An unknown error occurred."))
    }

    /// Quotes `string` for the shell: wraps it in single quotes and escapes any inside.
    private static func shellQuoted(_ string: String) -> String {
        "'" + string.replacing("'", with: #"'\''"#) + "'"
    }

    /// Quotes `string` as an AppleScript string literal.
    private static func appleScriptQuoted(_ string: String) -> String {
        let escaped = string
            .replacing("\\", with: "\\\\")
            .replacing("\"", with: "\\\"")
        return "\"" + escaped + "\""
    }
}
