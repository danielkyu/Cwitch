//
//  AppConfig+Function.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation

extension AppConfig {
    /// An entry in the `functions` mapping: a named command run with `cwitch fn <name>`.
    nonisolated struct Function: Equatable, Identifiable, Sendable {
        /// The function's name: its key in the `functions` mapping.
        var name: String
        /// The command, in zsh syntax. Arguments given to `cwitch fn` are available
        /// as `$@` (`$1`, `$2`, …), and `$0` is the function's name.
        var command: String

        /// Functions are identified by name, which is unique because it's a YAML mapping key.
        var id: String { name }
    }
}

extension AppConfig.Function {
    /// The body of a function entry as written in YAML; its name comes from the key.
    nonisolated struct Definition: Decodable, Sendable {
        var command: String

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            command = try container.decode(String.self, forKey: .command)

            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .command, in: container, debugDescription: "A function command can't be empty.")
            }
        }

        private nonisolated enum CodingKeys: String, CodingKey {
            case command
        }
    }

    /// Creates a function from its name and decoded YAML body.
    nonisolated init(name: String, definition: Definition) {
        self.init(name: name, command: definition.command)
    }
}
