// SPDX-License-Identifier: GPL-2.0-or-later

/// Colour codes in console and player-name text.
///
/// A code is `^` followed by any byte except another `^` (`Q_IsColorString`, `q_shared.h`), and takes no
/// room when the text is drawn.
extension String {
    /// The number of characters drawn when the text is printed, which leaves out colour codes
    /// (`Q_PrintStrlen`, `q_shared.c`).
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var printedLength: Int {
        let bytes = gameBytes
        var length = 0
        var index = 0
        while index < bytes.count {
            if Self.isColourCode(in: bytes, at: index) {
                index += 2
            } else {
                index += 1
                length += 1
            }
        }
        return length
    }

    /// The text without its colour codes and its bytes outside printable ASCII (`Q_CleanStr`, `q_shared.c`).
    ///
    /// Removal is one pass, so `^^1x` becomes `^x` and not `x`.
    ///
    /// - Complexity: O(*n*), where *n* is the length of the text.
    public var withoutColourCodes: String {
        let bytes = gameBytes
        var kept: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if Self.isColourCode(in: bytes, at: index) {
                index += 2
                continue
            }
            if (0x20...0x7E).contains(bytes[index]) { kept.append(bytes[index]) }
            index += 1
        }
        return String(gameBytes: kept)
    }

    /// Returns `true` if a colour code starts at `index`; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - bytes: The text.
    ///   - index: A position inside the text.
    /// - Returns: `true` for `^` followed by a byte other than `^`; otherwise, `false`.
    private static func isColourCode(in bytes: [UInt8], at index: Int) -> Bool {
        let escape = UInt8(ascii: "^")
        return bytes[index] == escape && index + 1 < bytes.count && bytes[index + 1] != escape
    }
}
