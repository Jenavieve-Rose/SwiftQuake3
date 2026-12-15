// SPDX-License-Identifier: GPL-2.0-or-later

/// An image that a material draws with, and how it is to be loaded (`R_FindImageFile`, `tr_image.c`).
///
/// ``MaterialStage/images`` and ``MaterialSky`` list them. The flags are those in force where the script names the
/// image, so a `nomipmaps` after a stage doesn't change the stage.
///
/// ```swift
/// if case .file(let path) = image.source { paths.insert(path) }
/// ```
public struct MaterialImage: Equatable, Sendable {
    /// Where an image comes from.
    ///
    /// ``MaterialImage/source`` holds an image's.
    public enum Source: Equatable, Sendable {
        /// A file, or one of the renderer's own images if the name starts with `*`.
        case file(String)

        /// The page of baked light that belongs to the surface, or plain white where it has none.
        case lightmap

        /// Plain white.
        case white

        /// The image shown in place of a file of the sky's that doesn't exist, with the file's path.
        ///
        /// id's renderer still looks for the file when it makes the material, so the path is kept.
        case placeholder(missing: String)
    }

    /// The names of the images that the renderer makes itself (`R_CreateBuiltinImages`).
    static let builtInNames: Set<String> = ["*default", "*white", "*identityLight", "*scratch", "*dlight", "*fog"]

    /// Where the image comes from.
    public let source: Source

    /// A Boolean value that indicates whether smaller versions are made for surfaces far away.
    public let hasMipmaps: Bool

    /// A Boolean value that indicates whether the player's setting for coarser images applies (`r_picmip`).
    public let canBeReduced: Bool

    /// A Boolean value that indicates whether the image's edge is repeated outside it, not the whole image.
    public let isClamped: Bool

    /// Creates an image.
    ///
    /// - Parameters:
    ///   - source: Where the image comes from.
    ///   - hasMipmaps: `true` to make smaller versions.
    ///   - canBeReduced: `true` to apply the setting for coarser images.
    ///   - isClamped: `true` to repeat only the image's edge.
    init(_ source: Source, hasMipmaps: Bool = false, canBeReduced: Bool = false, isClamped: Bool = false) {
        self.source = source
        self.hasMipmaps = hasMipmaps
        self.canBeReduced = canBeReduced
        self.isClamped = isClamped
    }
}
