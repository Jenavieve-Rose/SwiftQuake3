// SPDX-License-Identifier: GPL-2.0-or-later

extension InfoString {
    /// Returns an info string as one line for each pair, the key padded to 20 bytes (`Info_Print`,
    /// `common.c`).
    ///
    /// A key with no value ends the text with `MISSING VALUE`.
    ///
    /// ```swift
    /// InfoString.printedPairs(of: "\\sv_hostname\\noname")  // "sv_hostname         noname\n"
    /// ```
    ///
    /// - Parameter information: The info string.
    /// - Returns: The lines.
    public static func printedPairs(of information: String) -> String {
        var fields = information.gameBytes.split(separator: 0x5C, omittingEmptySubsequences: false)
        if information.gameBytes.first == 0x5C { fields.removeFirst() }
        if fields.last?.isEmpty == true { fields.removeLast() }
        var text = ""
        var index = 0
        while index < fields.count {
            let key = String(gameBytes: fields[index])
            text += key + String(repeating: " ", count: max(20 - fields[index].count, 0))
            guard index + 1 < fields.count else { return text + "MISSING VALUE\n" }
            text += String(gameBytes: fields[index + 1]) + "\n"
            index += 2
        }
        return text
    }
}
