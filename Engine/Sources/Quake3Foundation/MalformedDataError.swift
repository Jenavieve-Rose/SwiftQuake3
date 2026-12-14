// SPDX-License-Identifier: GPL-2.0-or-later

/// An error in a binary file or message, with where it was found.
///
/// ``BinaryReader`` throws it when data is too short, and decoders throw it, through
/// ``BinaryReader/malformed(_:)``, when a value makes no sense. No file from outside can stop the engine: the
/// caller reports the error and goes without the file.
///
/// ```swift
/// print(MalformedDataError(file: "maps/q3dm1.bsp", section: "planes", offset: 1, reason: "bad count"))
/// // maps/q3dm1.bsp, planes, offset 1: bad count
/// ```
public struct MalformedDataError: Error, Equatable, Sendable, CustomStringConvertible {
    /// The file's path in the game's search path, or another name for the data.
    public let file: String

    /// The part of the file that was being read, or an empty string for the file as a whole.
    public let section: String

    /// The distance in bytes from the start of the file to the bad value.
    public let offset: Int

    /// What is wrong, in a few words.
    public let reason: String

    /// Creates an error.
    ///
    /// - Parameters:
    ///   - file: The file's path in the game's search path.
    ///   - section: The part of the file that was being read. Empty means the file as a whole.
    ///   - offset: The distance in bytes from the start of the file to the bad value.
    ///   - reason: What is wrong, in a few words.
    public init(file: String, section: String = "", offset: Int, reason: String) {
        self.file = file
        self.section = section
        self.offset = offset
        self.reason = reason
    }

    /// The file, section, offset and reason on one line, as the console shows them.
    public var description: String {
        "\(file)\(section.isEmpty ? "" : ", \(section)"), offset \(offset): \(reason)"
    }
}
