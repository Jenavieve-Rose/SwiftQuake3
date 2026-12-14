// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation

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

    /// Returns the order of two paths with case and the kind of separator ignored (`FS_PathCmp`, `files.c`).
    ///
    /// `/`, `\\` and `:` are the same separator. Bytes of 0x80 or more sort before all others, because id's
    /// `char` is signed.
    ///
    /// ```swift
    /// GamePath.compare("Maps\\a.bsp", "maps/b.bsp")  // .orderedAscending
    /// ```
    ///
    /// - Parameters:
    ///   - first: A path.
    ///   - second: The path to compare it with.
    /// - Returns: The position of `first` relative to `second`.
    public static func compare(_ first: String, _ second: String) -> ComparisonResult {
        withSlashes(first).compareIgnoringCase(withSlashes(second))
    }

    /// Returns a path with `\\` and `:` turned into `/` (`FS_ConvertPath`, `files.c`).
    ///
    /// ```swift
    /// GamePath.withSlashes("maps\\q3dm1.bsp")  // "maps/q3dm1.bsp"
    /// ```
    ///
    /// - Parameter path: The path.
    /// - Returns: The path with one kind of separator.
    public static func withSlashes(_ path: String) -> String {
        let others = [UInt8(ascii: "\\"), UInt8(ascii: ":")]
        return String(gameBytes: path.gameBytes.map { others.contains($0) ? UInt8(ascii: "/") : $0 })
    }
}
