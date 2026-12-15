// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
import Quake3Foundation
import Testing

/// The maps made for a trace, which carries them whole.
///
/// `Reference/collision.py` describes them.
public enum TestMaps {
    /// Returns a map that a trace carries.
    ///
    /// - Parameters:
    ///   - path: The map's path.
    ///   - trace: The trace.
    /// - Returns: The map.
    /// - Throws: The decoder's error, or an expectation's when the trace has no such map.
    public static func file(_ path: String, in trace: ReferenceTrace) throws -> BSPFile {
        let step = try #require(trace.steps.first { $0.verb == "loose" && $0.field(0).hasSuffix(path) })
        return try BSPFile(contents: Array(step.field(1).gameBytes.dropFirst()), file: path)
    }
}
