// SPDX-License-Identifier: GPL-2.0-or-later

/// Helpers for the game's `/`-separated paths.
///
/// Paths inside the game's search path are plain text, not URLs. It has no cases because it is never
/// instantiated.
///
/// ```swift
/// GamePath.adding(defaultExtension: ".cfg", to: "autoexec")  // "autoexec.cfg"
/// ```
public enum GamePath {
    /// The size of id's path buffers in bytes, with their terminating zero (`MAX_QPATH`, `q_shared.h`).
    public static let maximumLength = 64

    /// Returns a path with an extension added if its file name has none (`COM_DefaultExtension`, `q_shared.c`).
    ///
    /// A dot that is the path's very first character doesn't count as an extension, because id's search stops
    /// before it.
    ///
    /// ```swift
    /// GamePath.adding(defaultExtension: ".cfg", to: "a.b/c")  // "a.b/c.cfg"
    /// ```
    ///
    /// - Parameters:
    ///   - defaultExtension: The extension with its dot.
    ///   - path: The path to complete.
    /// - Returns: The path, with the extension when it was missing.
    public static func adding(defaultExtension: String, to path: String) -> String {
        for byte in path.utf8.dropFirst().reversed() {
            if byte == UInt8(ascii: "/") { break }
            if byte == UInt8(ascii: ".") { return path }
        }
        return path + defaultExtension
    }
}
