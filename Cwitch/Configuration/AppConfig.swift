//
//  AppConfig.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Yams

/// The parsed contents of `~/.cwitch/config.yaml`.
///
/// ```yaml
/// environments:
///   prod:
///     overlay:
///       enabled: true
///       text:
///         blink: 0.5
///         color: "FF1700"
///         size: 128
///         transparency: 0.3
///     hooks:
///       load:
///         - ~/.cwitch/hooks/prod/load.sh
///       unload:
///         - ~/.cwitch/hooks/prod/unload.sh
/// functions:
///   print:
///     command: echo $PWD $@
/// ```
///
/// Model types are `nonisolated` so they can be created and passed around on
/// any thread, rather than defaulting to the main actor like the rest of the app.
nonisolated struct AppConfig: Decodable, Equatable, Sendable {
    /// The environments defined in the file, in the order they appear.
    var environments: [Environment]
    /// The functions defined in the file, in the order they appear.
    var functions: [Function]

    /// Parses a configuration from YAML text.
    init(yaml: String) throws {
        self = try YAMLDecoder().decode(AppConfig.self, from: yaml)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        environments = try Self.decodeNamedEntries(Environment.Definition.self, forKey: .environments, in: container)
            .map { Environment(name: $0.name, definition: $0.definition) }
        functions = try Self.decodeNamedEntries(Function.Definition.self, forKey: .functions, in: container)
            .map { Function(name: $0.name, definition: $0.definition) }
    }

    /// Decodes a mapping of user-chosen names to definitions, such as `environments`.
    ///
    /// Entries are decoded key by key (rather than as a `Dictionary`) so the order
    /// from the file is preserved; Yams reports `allKeys` in document order. A
    /// missing key, or one with no entries (which YAML reads as null), gives no entries.
    private static func decodeNamedEntries<Definition: Decodable>(
        _ type: Definition.Type,
        forKey key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [(name: String, definition: Definition)] {
        guard container.contains(key), try !container.decodeNil(forKey: key) else { return [] }

        let entries = try container.nestedContainer(keyedBy: AnyCodingKey.self, forKey: key)
        return try entries.allKeys.map { entryKey in
            let definition = try entries.decode(type, forKey: entryKey)
            return (name: entryKey.stringValue, definition: definition)
        }
    }

    private nonisolated enum CodingKeys: String, CodingKey {
        case environments, functions
    }
}

/// A coding key for mappings whose keys are user-defined names.
private nonisolated struct AnyCodingKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }
}
