//
//  AppConfig+HexColor.swift
//  Cwitch
//
//  Created by Daniel on 11/16/26.
//

import Foundation

extension AppConfig {
    /// An opaque RGB color written in the config as six hex digits, `"RRGGBB"`.
    ///
    /// A leading `#` is also accepted, but then the value must be quoted: in YAML an
    /// unquoted `#` after a space begins a comment. Quoting is recommended either
    /// way, since a value made only of digits (such as `000000`) is otherwise a number.
    nonisolated struct HexColor: Decodable, Equatable, Sendable {
        var red: UInt8
        var green: UInt8
        var blue: UInt8

        init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let digits = string.hasPrefix("#") ? string.dropFirst() : Substring(string)

            guard digits.count == 6,
                  digits.allSatisfy(\.isHexDigit),
                  let value = UInt32(digits, radix: 16)
            else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Expected a color as six hex digits (\"RRGGBB\"), but found \"\(string)\"."
                )
            }

            self.init(
                red: UInt8(truncatingIfNeeded: value >> 16),
                green: UInt8(truncatingIfNeeded: value >> 8),
                blue: UInt8(truncatingIfNeeded: value)
            )
        }
    }
}
