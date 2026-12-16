// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// A model and its less detailed versions (`RE_RegisterModel`, `tr_model.c`).
///
/// The versions are files of their own: `head_1.md3` and `head_2.md3` beside `head.md3`. The farther away a model
/// is, the higher the level that is drawn. ``GameAssets/model(at:)`` finds and loads them.
///
/// ```swift
/// let level = levels.models[min(wanted, levels.models.count - 1)]
/// ```
public struct ModelLevels: Equatable, Sendable {
    /// The most versions a model can have, the full one included (`MD3_MAX_LODS`, `qfiles.h`).
    public static let maximumCount = 3

    /// The versions, the most detailed first.
    ///
    /// There is at least one.
    public let models: [MD3Model]

    /// Returns the path of one version of a model.
    ///
    /// ```swift
    /// ModelLevels.path(ofLevel: 1, of: "models/ammo/grenade1.md3")  // "models/ammo/grenade1_1.md3"
    /// ```
    ///
    /// - Parameters:
    ///   - level: The level, 0 for the full model.
    ///   - path: The full model's path.
    /// - Returns: The path, which for a level above 0 always ends in `.md3`.
    public static func path(ofLevel level: Int, of path: String) -> String {
        guard level > 0 else { return path }
        let bytes = path.gameBytes
        let stem = bytes.lastIndex(of: UInt8(ascii: ".")).map { bytes[..<$0] } ?? bytes[...]
        return String(gameBytes: stem) + "_\(level).md3"
    }
}
