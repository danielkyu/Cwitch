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
/// ```
///
/// Model types are `nonisolated` so they can be created and passed around on
/// any thread, rather than defaulting to the main actor like the rest of the app.
nonisolated struct AppConfig: Decodable, Equatable, Sendable {
    /// The environments defined in the file, in the order they appear.
    var environments: [Environment]

    /// Parses a configuration from YAML text.
    init(yaml: String) throws {
        self = try YAMLDecoder().decode(AppConfig.self, from: yaml)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // A bare `environments:` key with no entries decodes as null; treat it as empty.
        guard container.contains(.environments), try !container.decodeNil(forKey: .environments) else {
            environments = []
            return
        }

        // `environments` is a mapping of name -> definition. It's decoded key by key
        // (rather than as a Dictionary) so the order from the file is preserved;
        // Yams reports `allKeys` in document order.
        let entries = try container.nestedContainer(keyedBy: AnyCodingKey.self, forKey: .environments)
        environments = try entries.allKeys.map { key in
            let definition = try entries.decode(Environment.Definition.self, forKey: key)
            return Environment(name: key.stringValue, definition: definition)
        }
    }

    private nonisolated enum CodingKeys: String, CodingKey {
        case environments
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
