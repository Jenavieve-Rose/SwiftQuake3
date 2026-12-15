// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A layer of a material (`shaderStage_t`, `tr_local.h`).
///
/// The layers are drawn over each other. Each has an image, says how the image lies on the surface and what it is
/// multiplied by, and how the result goes with what is there already. ``MaterialDefinition/stages`` lists them.
///
/// ```swift
/// for stage in material.stages where !stage.isDetail || showsDetail { draw(stage) }
/// ```
public struct MaterialStage: Equatable, Sendable {
    /// The most images an animation can have (`MAX_IMAGE_ANIMATIONS`).
    public static let maximumImageCount = 8

    /// The most texture modifiers a stage can have (`TR_MAX_TEXMODS`).
    public static let maximumModifierCount = 4

    /// The images.
    ///
    /// More than one is an animation, and none is a mistake the renderer deals with.
    public internal(set) var images: [MaterialImage] = []

    /// The number of images of an animation shown in a second.
    public internal(set) var imagesPerSecond: Float = 0

    /// The name of the film that takes the place of ``images``, or `nil`.
    public internal(set) var videoName: String?

    /// A Boolean value that indicates whether the script names `$lightmap` in the stage, even if another image
    /// follows.
    public internal(set) var usesLightmap = false

    /// Where the image lies on the surface, or `nil` to use the lightmap's place when ``usesLightmap`` is `true`,
    /// and otherwise the surface's own.
    public internal(set) var coordinates: TextureCoordinates?

    /// The movements of the image, at most ``maximumModifierCount``, in the order they apply.
    public internal(set) var textureModifiers: [TextureModifier] = []

    /// What the image's colour is multiplied by.
    public internal(set) var colour = ColourSource.identityLighting

    /// What the image's alpha is multiplied by.
    public internal(set) var alpha = AlphaSource.identity

    /// What the stage's colour is multiplied by before it is added to the rest, or `nil` when nothing is blended.
    public internal(set) var sourceBlend: BlendFactor?

    /// What the colour that is there already is multiplied by, or `nil` when nothing is blended.
    ///
    /// A script can leave this out after a source factor, which id's renderer stops the game for.
    public internal(set) var destinationBlend: BlendFactor?

    /// Which pixels are drawn by their alpha, or `nil` for all.
    public internal(set) var alphaTest: AlphaTest?

    /// A Boolean value that indicates whether only pixels at exactly the depth that is there already are drawn.
    public internal(set) var requiresEqualDepth = false

    /// A Boolean value that indicates whether the stage hides what is drawn behind it later.
    public internal(set) var writesDepth = true

    /// A Boolean value that indicates whether the player can turn the stage off (`r_detailtextures`).
    public internal(set) var isDetail = false
}

/// Where an image lies on a surface (`texCoordGen_t`, `tr_local.h`).
///
/// ``MaterialStage/coordinates`` holds a stage's.
///
/// ```swift
/// if case .vectors(let s, let t) = coordinates { place = SIMD2(position.dot(s), position.dot(t)) }
/// ```
public enum TextureCoordinates: Equatable, Sendable {
    /// Where the map or model puts images.
    case surface

    /// Where the map puts the lightmap.
    case lightmap

    /// Where a reflection would be.
    case environment

    /// Along two vectors through the world.
    case vectors(Vector3, Vector3)
}

/// What an image's colour is multiplied by (`colorGen_t`, `tr_local.h`).
///
/// ``MaterialStage/colour`` holds a stage's.
///
/// ```swift
/// if case .constant(let colour) = stage.colour { tint = colour }
/// ```
public enum ColourSource: Equatable, Sendable {
    /// White, at the brightness that leaves room for bright lights (`tr.identityLight`).
    case identityLighting

    /// Full white.
    case identity

    /// The entity's colour.
    case entity

    /// The opposite of the entity's colour.
    case oneMinusEntity

    /// The vertices' colours as they are.
    case exactVertex

    /// The vertices' colours, at the brightness of ``identityLighting``.
    case vertex

    /// The opposite of the vertices' colours.
    case oneMinusVertex

    /// A grey that changes over time.
    case wave(MaterialWave)

    /// The light that falls on the entity.
    case lightingDiffuse

    /// One colour, as red, green and blue.
    case constant(SIMD3<UInt8>)
}

/// What an image's alpha is multiplied by (`alphaGen_t`, `tr_local.h`).
///
/// ``MaterialStage/alpha`` holds a stage's.
///
/// ```swift
/// if case .constant(let alpha) = stage.alpha { opacity = Float(alpha) / 255 }
/// ```
public enum AlphaSource: Equatable, Sendable {
    /// Full alpha.
    case identity

    /// Nothing of its own: the alpha is left as ``MaterialStage/colour`` sets it.
    case skip

    /// The entity's alpha.
    case entity

    /// The opposite of the entity's alpha.
    case oneMinusEntity

    /// The vertices' alpha.
    case vertex

    /// The opposite of the vertices' alpha.
    case oneMinusVertex

    /// How strongly the surface reflects a light to the player.
    case lightingSpecular

    /// An alpha that changes over time.
    case wave(MaterialWave)

    /// An alpha that grows with the distance, up to ``MaterialDefinition/portalRange``.
    case portal

    /// One alpha.
    case constant(UInt8)
}

/// What a colour is multiplied by when two are blended (`GLS_SRCBLEND_BITS`, `GLS_DSTBLEND_BITS`).
///
/// The source is the stage, and the destination what is there already. ``MaterialStage/sourceBlend`` and
/// ``MaterialStage/destinationBlend`` hold a stage's.
///
/// ```swift
/// let isAdditive = stage.sourceBlend == .one && stage.destinationBlend == .one
/// ```
public enum BlendFactor: Hashable, CaseIterable, Sendable {
    /// 0, so the colour is left out.
    case zero

    /// 1, so the colour is taken whole.
    case one

    /// The source's colour. Only a factor of the destination.
    case sourceColour

    /// The opposite of the source's colour. Only a factor of the destination.
    case oneMinusSourceColour

    /// The destination's colour. Only a factor of the source.
    case destinationColour

    /// The opposite of the destination's colour. Only a factor of the source.
    case oneMinusDestinationColour

    /// The source's alpha.
    case sourceAlpha

    /// The opposite of the source's alpha.
    case oneMinusSourceAlpha

    /// The destination's alpha.
    case destinationAlpha

    /// The opposite of the destination's alpha.
    case oneMinusDestinationAlpha

    /// The smaller of the source's alpha and the opposite of the destination's. Only a factor of the source.
    case sourceAlphaSaturated
}

/// Which pixels of a stage are drawn, by their alpha (`GLS_ATEST_BITS`).
///
/// ``MaterialStage/alphaTest`` holds a stage's.
///
/// ```swift
/// let isCutOut = stage.alphaTest != nil
/// ```
public enum AlphaTest: Hashable, CaseIterable, Sendable {
    /// Those with any alpha at all.
    case greaterThanZero

    /// Those with an alpha below one half.
    case lessThanHalf

    /// Those with an alpha of one half or more.
    case atLeastHalf
}
