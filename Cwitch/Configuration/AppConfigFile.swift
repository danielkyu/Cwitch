//
//  AppConfigFile.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation

/// Locates, creates and loads Cwitch's configuration file, `~/.cwitch/config.yaml`.
enum AppConfigFile {
    /// The default location of the configuration file.
    nonisolated static let defaultURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: ".cwitch", directoryHint: .isDirectory)
        .appending(path: "config.yaml", directoryHint: .notDirectory)

    /// The contents written when no configuration file exists yet.
    static let defaultContents = "environments:\n"

    /// Loads and parses the configuration file at `url`.
    ///
    /// If the file doesn't exist, it is created (along with any missing parent
    /// directories) containing ``defaultContents`` before being parsed.
    ///
    /// - Throws: A file-system error if the file can't be read or created, or a
    ///   `DecodingError` if its contents aren't a valid configuration.
    static func loadOrCreate(at url: URL = defaultURL) throws -> AppConfig {
        try AppConfig(yaml: readOrCreate(at: url))
    }

    /// A readable explanation of an error thrown by ``loadOrCreate(at:)``.
    ///
    /// Decoding errors name the offending key (for example
    /// `environments.prod.overlay.text.color`); YAML syntax errors include the
    /// line and column.
    static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.dataCorrupted(let context):
            describe(context)
        case DecodingError.keyNotFound(let key, let context):
            describe(context, appending: key, fallback: String(localized: "This key is required."))
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            describe(context)
        default:
            String(describing: error)
        }
    }

    private static func describe(
        _ context: DecodingError.Context,
        appending key: (any CodingKey)? = nil,
        fallback: String? = nil
    ) -> String {
        let path = (context.codingPath + [key].compactMap { $0 })
            .map(\.stringValue)
            .joined(separator: ".")
        let detail = fallback ?? context.debugDescription
        return path.isEmpty ? detail : "\(path): \(detail)"
    }

    /// Returns the text of the file at `url`, creating it with defaults if it's missing.
    private static func readOrCreate(at url: URL) throws -> String {
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            // Private to the current user: it holds the config, hook scripts and the command socket.
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            // `.withoutOverwriting` guarantees an existing file is never clobbered.
            try Data(defaultContents.utf8).write(to: url, options: .withoutOverwriting)
            return defaultContents
        }
    }
}
