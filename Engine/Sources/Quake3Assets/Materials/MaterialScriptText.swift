// SPDX-License-Identifier: GPL-2.0-or-later

/// A file of material definitions.
///
/// ``MaterialLibrary`` takes all of a game's scripts at once, because which of two definitions counts depends on
/// the order of the files.
///
/// ```swift
/// let script = MaterialScript(path: "scripts/sky.shader", contents: bytes)
/// ```
public struct MaterialScript: Equatable, Sendable {
    /// The file's path, for warnings.
    public let path: String

    /// The file's text.
    ///
    /// A zero byte ends it.
    public let contents: [UInt8]

    /// Creates a script.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - contents: The file's text.
    public init(path: String, contents: [UInt8]) {
        self.path = path
        self.contents = contents
    }
}

/// All material scripts as one text, without comments (`s_shaderText`, `ScanAndLoadShaderFiles`, `tr_shader.c`).
///
/// id puts the files behind each other, the last one first, and cuts out the comments. Both show: a definition
/// that isn't closed goes on into the next file, and a comment in the middle of a word joins its halves.
/// ``MaterialLibrary`` makes one and ``MaterialReader`` reads from it. The text remembers where each part came
/// from, which id's doesn't.
struct MaterialScriptText: Sendable {
    /// A place in the text from which on everything is from one line of one file.
    private struct Origin {
        /// The position in ``MaterialScriptText/bytes``.
        let position: Int

        /// The file's path.
        let file: String

        /// The line's number in the file, where the first is 1.
        let line: Int
    }

    /// The text.
    private(set) var bytes: [UInt8] = []

    /// The position of each file's first byte, in the order the files were given in.
    private(set) var fileStarts: [Int]

    /// Where the parts of the text are from, by position.
    private var origins: [Origin] = []

    /// Joins scripts.
    ///
    /// - Parameter scripts: The files in the order of the file system's list.
    init(_ scripts: [MaterialScript]) {
        fileStarts = [Int](repeating: 0, count: scripts.count)
        for (index, script) in scripts.enumerated().reversed() {
            bytes.append(UInt8(ascii: "\n"))
            fileStarts[index] = bytes.count
            append(script)
        }
    }

    /// Returns where a byte of the text is from.
    ///
    /// - Parameter position: The byte's position.
    /// - Returns: The file's path and the line's number. They are empty and 0 for a text without words.
    func place(of position: Int) -> (file: String, line: Int) {
        var range = origins.indices
        while !range.isEmpty {
            let middle = range.lowerBound + range.count / 2
            if origins[middle].position <= position {
                range = (middle + 1)..<range.upperBound
            } else {
                range = range.lowerBound..<middle
            }
        }
        guard range.lowerBound > 0 else { return ("", 0) }
        let origin = origins[range.lowerBound - 1]
        return (origin.file, origin.line)
    }

    /// Adds a file without its comments and repeated whitespace (`COM_Compress`, `q_shared.c`).
    ///
    /// - Parameter script: The file.
    private mutating func append(_ script: MaterialScript) {
        let source = Array(script.contents.prefix { $0 != 0 })
        var index = 0
        var line = 1
        var hasLineBreak = false
        var hasSpace = false
        while index < source.count {
            let start = index
            let byte = source[index]
            let next = index + 1 < source.count ? source[index + 1] : 0
            switch (byte, next) {
            case (UInt8(ascii: "/"), UInt8(ascii: "/")):
                index = source[index...].firstIndex(of: UInt8(ascii: "\n")) ?? source.count
            case (UInt8(ascii: "/"), UInt8(ascii: "*")):
                // The star of the opening also counts as that of the closing, as in `/*/`.
                while index < source.count, !source[index...].starts(with: "*/".utf8) { index += 1 }
                index = min(index + 2, source.count)
            case (UInt8(ascii: "\n"), _), (UInt8(ascii: "\r"), _):
                hasLineBreak = true
                index += 1
            case (UInt8(ascii: " "), _), (UInt8(ascii: "\t"), _):
                hasSpace = true
                index += 1
            default:
                if hasLineBreak {
                    bytes.append(UInt8(ascii: "\n"))
                } else if hasSpace {
                    bytes.append(UInt8(ascii: " "))
                }
                (hasLineBreak, hasSpace) = (false, false)
                if origins.last?.line != line || origins.last?.file != script.path {
                    origins.append(Origin(position: bytes.count, file: script.path, line: line))
                }
                // Text in quotes is kept as it is.
                index += 1
                if byte == UInt8(ascii: "\"") {
                    let end = source[index...].firstIndex(of: byte)
                    index = end.map { $0 + 1 } ?? source.count
                }
                bytes += source[start..<index]
            }
            line += source[start..<index].count { $0 == UInt8(ascii: "\n") }
        }
    }
}
