// SPDX-License-Identifier: GPL-2.0-or-later

/// What came of loading one file.
///
/// The game goes on without an image, model or sound it can't load, so a mistake in a file is a warning and not an
/// error. ``GameAssets`` returns one for each file it is asked for.
///
/// ```swift
/// let asset = assets.sound(at: "sound/items/respawn1.wav")
/// for warning in asset.warnings { print(warning) }
/// ```
public struct LoadedAsset<Value: Sendable>: Sendable {
    /// The name that was asked for.
    public let path: String

    /// The decoded file, or `nil` when there is none or it can't be decoded.
    public let value: Value?

    /// What is wrong with the file.
    ///
    /// A file that doesn't exist has none, as some names are only tried.
    public let warnings: [String]

    /// Creates a result.
    ///
    /// - Parameters:
    ///   - path: The name that was asked for.
    ///   - value: The decoded file, if there is one.
    ///   - warnings: What is wrong with the file.
    init(path: String, value: Value?, warnings: [String] = []) {
        self.path = path
        self.value = value
        self.warnings = warnings
    }
}

extension LoadedAsset: Equatable where Value: Equatable {}
