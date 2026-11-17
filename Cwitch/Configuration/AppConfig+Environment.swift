//
//  AppConfig+Environment.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation

extension AppConfig {
    /// An entry in the `environments` mapping.
    nonisolated struct Environment: Equatable, Identifiable, Sendable {
        /// The environment's name: its key in the `environments` mapping.
        var name: String
        /// Environment variables given to this environment's hooks, processes and
        /// functions while it's active.
        var vars: [String: String]
        /// How the on-screen overlay looks while this environment is active.
        var overlay: Overlay
        /// Long-running commands kept running while this environment is active.
        var processes: [ProcessDescriptor]
        /// Scripts run when this environment is loaded and unloaded.
        var hooks: Hooks

        /// Environments are identified by name, which is unique because it's a YAML mapping key.
        var id: String { name }
    }
}

extension AppConfig.Environment {
    /// The body of an environment entry as written in YAML; its name comes from the key.
    nonisolated struct Definition: Decodable, Sendable {
        /// Empty if `vars` is omitted.
        var vars: [String: String]
        var overlay: Overlay
        /// Empty if `processes` is omitted.
        var processes: [ProcessDescriptor]
        /// Empty if `hooks` is omitted.
        var hooks: Hooks

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // Every YAML scalar decodes as its text, so `PORT: 4306` gives "4306".
            vars = try container.decodeIfPresent([String: String].self, forKey: .vars) ?? [:]
            overlay = try container.decode(Overlay.self, forKey: .overlay)
            processes = try container.decodeIfPresent([ProcessDescriptor].self, forKey: .processes) ?? []
            hooks = try container.decodeIfPresent(Hooks.self, forKey: .hooks) ?? Hooks()

            // Names must be usable in a shell: letters, digits and underscores, not starting with a digit.
            for name in vars.keys.sorted() where name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) == nil {
                throw DecodingError.dataCorruptedError(
                    forKey: .vars,
                    in: container,
                    debugDescription: "“\(name)” isn't a valid environment variable name. Use letters, digits and underscores, not starting with a digit."
                )
            }

            var names = Set<String>()
            for process in processes where !names.insert(process.name).inserted {
                throw DecodingError.dataCorruptedError(
                    forKey: .processes,
                    in: container,
                    debugDescription: "Process names must be unique within an environment, but “\(process.name)” is used more than once."
                )
            }
        }

        private nonisolated enum CodingKeys: String, CodingKey {
            case hooks, overlay, processes, vars
        }
    }

    /// Creates an environment from its name and decoded YAML body.
    nonisolated init(name: String, definition: Definition) {
        self.init(
            name: name,
            vars: definition.vars,
            overlay: definition.overlay,
            processes: definition.processes,
            hooks: definition.hooks
        )
    }
}

extension AppConfig.Environment {
    /// The `overlay` section of an environment.
    nonisolated struct Overlay: Decodable, Equatable, Sendable {
        /// Whether the overlay is shown.
        var enabled: Bool
        /// How the overlay's text looks. Uses ``TextStyle/default`` if `text` is omitted.
        var text: TextStyle

        init(enabled: Bool, text: TextStyle = .default) {
            self.enabled = enabled
            self.text = text
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                enabled: try container.decode(Bool.self, forKey: .enabled),
                text: try container.decodeIfPresent(TextStyle.self, forKey: .text) ?? .default
            )
        }

        private nonisolated enum CodingKeys: String, CodingKey {
            case enabled, text
        }

        /// The `overlay.text` section. Every property is optional in YAML and
        /// falls back to the matching value in ``default``.
        ///
        /// Named `TextStyle` rather than `Text` to avoid confusion with SwiftUI's `Text` view.
        nonisolated struct TextStyle: Decodable, Equatable, Sendable {
            /// The style used for any property not given in the config.
            static let `default` = TextStyle(
                blink: 0,
                color: AppConfig.HexColor(red: 0xFF, green: 0x17, blue: 0x00),
                size: 128,
                transparency: 0.3
            )

            /// How long, in seconds, the text stays shown and then hidden while
            /// blinking. `0` turns blinking off. Never negative.
            var blink: Double
            /// The text color.
            var color: AppConfig.HexColor
            /// The font size, in points. Always greater than 0.
            var size: Double
            /// How see-through the text is, from 0 (opaque) to 1 (invisible).
            var transparency: Double

            /// Whether the text blinks.
            var blinks: Bool { blink > 0 }

            init(blink: Double, color: AppConfig.HexColor, size: Double, transparency: Double) {
                self.blink = blink
                self.color = color
                self.size = size
                self.transparency = transparency
            }

            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                let defaults = Self.default
                let blink = try container.decodeIfPresent(Double.self, forKey: .blink) ?? defaults.blink
                let color = try container.decodeIfPresent(AppConfig.HexColor.self, forKey: .color) ?? defaults.color
                let size = try container.decodeIfPresent(Double.self, forKey: .size) ?? defaults.size
                let transparency = try container.decodeIfPresent(Double.self, forKey: .transparency) ?? defaults.transparency

                guard blink >= 0 else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .blink,
                        in: container,
                        debugDescription: "Expected a blink interval of 0 (off) or more seconds, but found \(blink)."
                    )
                }
                guard size > 0 else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .size,
                        in: container,
                        debugDescription: "Expected a size greater than 0, but found \(size)."
                    )
                }
                guard (0...1).contains(transparency) else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .transparency,
                        in: container,
                        debugDescription: "Expected a transparency from 0 to 1, but found \(transparency)."
                    )
                }

                self.init(blink: blink, color: color, size: size, transparency: transparency)
            }

            private nonisolated enum CodingKeys: String, CodingKey {
                case blink, color, size, transparency
            }
        }
    }

    /// An entry in an environment's `processes` list: a command kept running
    /// while the environment is active.
    ///
    /// Named `ProcessDescriptor` rather than `Process` to avoid confusion with Foundation's `Process`.
    nonisolated struct ProcessDescriptor: Decodable, Equatable, Identifiable, Sendable {
        /// A name for the process, unique within its environment. Labels its output in the Console.
        var name: String
        /// The command to run, in zsh syntax.
        var command: String

        var id: String { name }

        init(name: String, command: String) {
            self.name = name
            self.command = command
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let name = try container.decode(String.self, forKey: .name)
            let command = try container.decode(String.self, forKey: .command)

            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .name, in: container, debugDescription: "A process name can't be empty.")
            }
            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .command, in: container, debugDescription: "A process command can't be empty.")
            }

            self.init(name: name, command: command)
        }

        private nonisolated enum CodingKeys: String, CodingKey {
            case name, command
        }
    }

    /// The `hooks` section of an environment: scripts run when it's loaded and unloaded.
    /// Both lists are optional and default to empty.
    nonisolated struct Hooks: Decodable, Equatable, Sendable {
        /// Paths of scripts to run, in order, when switching to this environment.
        /// Paths may start with `~`, which still needs expanding before use.
        var load: [String]
        /// Paths of scripts to run, in order, when switching away from this environment.
        var unload: [String]

        init(load: [String] = [], unload: [String] = []) {
            self.load = load
            self.unload = unload
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                load: try container.decodeIfPresent([String].self, forKey: .load) ?? [],
                unload: try container.decodeIfPresent([String].self, forKey: .unload) ?? []
            )
        }

        private nonisolated enum CodingKeys: String, CodingKey {
            case load, unload
        }
    }
}
