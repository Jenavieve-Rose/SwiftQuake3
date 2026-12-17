// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/q_shared.c (`COM_Compress`)

/// The squeezing of a script's text that id's bot library does to each file it reads (`COM_Compress`,
/// `q_shared.c`).
///
/// Comments go, a run of spaces and tabs becomes one space, and a run of line breaks, with any spaces among them,
/// becomes one line break; text in double quotes is kept as it is. So the lines a token is reported on are counted
/// in the squeezed text, not the file.
///
/// ```swift
/// ScriptCompression.compressed(Array("a  // note\n\n b".utf8))  // "a\nb"
/// ```
enum ScriptCompression {
    /// Returns a script's text squeezed as `COM_Compress` squeezes it.
    ///
    /// The text ends at its first zero byte. A `/*` comment ends at the first `*/` after its slash, so `/*/` is a
    /// whole comment, as in id's code.
    ///
    /// - Parameter text: The text.
    /// - Returns: The squeezed text, without a zero at its end.
    /// - Complexity: O(*n*), where *n* is the length of the text.
    static func compressed(_ text: [UInt8]) -> [UInt8] {
        let input = Array(text.prefix { $0 != 0 })
        var output: [UInt8] = []
        output.reserveCapacity(input.count)
        var index = 0
        var hasLineBreak = false
        var hasSpace = false
        let byte = { (offset: Int) in offset < input.count ? input[offset] : 0 }
        while index < input.count {
            let character = input[index]
            if character == UInt8(ascii: "/") && byte(index + 1) == UInt8(ascii: "/") {
                while index < input.count && input[index] != UInt8(ascii: "\n") { index += 1 }
            } else if character == UInt8(ascii: "/") && byte(index + 1) == UInt8(ascii: "*") {
                while index < input.count && (input[index] != UInt8(ascii: "*") || byte(index + 1) != UInt8(ascii: "/"))
                {
                    index += 1
                }
                if index < input.count { index += 2 }
            } else if character == UInt8(ascii: "\n") || character == UInt8(ascii: "\r") {
                hasLineBreak = true
                index += 1
            } else if character == UInt8(ascii: " ") || character == UInt8(ascii: "\t") {
                hasSpace = true
                index += 1
            } else {
                if hasLineBreak {
                    output.append(UInt8(ascii: "\n"))
                    hasLineBreak = false
                    hasSpace = false
                }
                if hasSpace {
                    output.append(UInt8(ascii: " "))
                    hasSpace = false
                }
                output.append(character)
                index += 1
                if character == UInt8(ascii: "\"") {
                    while index < input.count && input[index] != UInt8(ascii: "\"") {
                        output.append(input[index])
                        index += 1
                    }
                    if index < input.count {
                        output.append(input[index])
                        index += 1
                    }
                }
            }
        }
        return output
    }
}
