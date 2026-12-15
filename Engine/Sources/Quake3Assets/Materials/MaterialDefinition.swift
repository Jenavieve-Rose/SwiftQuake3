// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// How a surface looks, as a material script describes it (`shader_t`, `tr_local.h`).
///
/// id calls these shaders. A definition is plain data: the images are names, nothing has been given to the GPU, and
/// what id's `FinishShader` works out from the stages is left to the renderer. ``MaterialLibrary`` parses them.
///
/// ```swift
/// if let material = library.definition(named: "textures/base_wall/glass01"), material.isUsable { build(material) }
/// ```
public struct MaterialDefinition: Equatable, Sendable {
    /// Which sides of a surface are left out (`cullType_t`).
    ///
    /// ``MaterialDefinition/culling`` holds a material's.
    public enum Culling: Equatable, Sendable {
        /// The back is left out, so the surface is seen from the front.
        case back

        /// The front is left out, so the surface is seen from behind.
        case front

        /// Both sides are drawn.
        case none
    }

    /// The name, as the script writes it.
    public let name: String

    /// A Boolean value that indicates whether the script makes sense.
    ///
    /// The game shows its placeholder for a material that doesn't, and the rest of the values mean nothing.
    public internal(set) var isUsable = false

    /// What is wrong with the script, in the order it was found.
    public internal(set) var warnings: [MaterialWarning] = []

    /// The layers, at most ``maximumStageCount``, the first one drawn first.
    public internal(set) var stages: [MaterialStage] = []

    /// The stage that was being read when the script turned out to be unusable, or `nil`.
    ///
    /// id's `ParseStage` marks a stage active before it reads it, so `FinishShader` and the renderer still see the
    /// part that was read: maps draw unusable materials with it. See ``UnfinishedStage``.
    public internal(set) var unfinishedStage: UnfinishedStage?

    /// The changes to the surface's shape, at most ``maximumDeformCount``, in the order they apply.
    public internal(set) var deforms: [MaterialDeform] = []

    /// The sky the surface opens onto, or `nil` when it is no sky.
    public internal(set) var sky: MaterialSky?

    /// The fog a brush of the material is filled with, or `nil`.
    public internal(set) var fog: MaterialFog?

    /// The sun the material gives its map, or `nil`.
    ///
    /// It counts even when the material isn't usable.
    public internal(set) var sun: MaterialSun?

    /// The place in the order of drawing, one of those in ``MaterialSort``, or 0 when the script doesn't say.
    public internal(set) var sort: Float = 0

    /// Which sides of the surface are left out.
    public internal(set) var culling = Culling.back

    /// The properties of the surface that the script gives.
    public internal(set) var surfaceFlags: SurfaceFlags = []

    /// The kinds of space that the script gives.
    public internal(set) var contentFlags: ContentFlags = []

    /// The distance in world units at which a portal has faded out, or 0 when the script doesn't say.
    public internal(set) var portalRange: Float = 0

    /// The time in seconds at which the material's movements stop, or 0 when they go on.
    public internal(set) var clampTime: Float = 0

    /// A Boolean value that indicates whether the surface is drawn a little nearer, for marks on a wall.
    public internal(set) var hasPolygonOffset = false

    /// A Boolean value that indicates whether surfaces of several entities can be drawn together.
    public internal(set) var isEntityMergeable = false

    /// The most stages a material can have (`MAX_SHADER_STAGES`).
    public static let maximumStageCount = 8

    /// The most deforms a material can have (`MAX_SHADER_DEFORMS`).
    public static let maximumDeformCount = 3

    /// Creates a definition with the values id starts from.
    ///
    /// - Parameter name: The material's name.
    init(name: String) { self.name = name }
}

/// Something wrong in a material script.
///
/// ``MaterialDefinition/warnings`` lists them. The message is what id's renderer prints; the place is the port's
/// addition.
///
/// ```swift
/// log("\(warning.file):\(warning.line): \(warning.message)")
/// ```
public struct MaterialWarning: Equatable, Sendable {
    /// What is wrong, in id's words.
    public let message: String

    /// The path of the script.
    public let file: String

    /// The number of the line with the last word read, where the first line is 1.
    public let line: Int
}

/// The order in which materials are drawn (`shaderSort_t`, `tr_local.h`).
///
/// ``MaterialDefinition/sort`` can also be a number between these. It has no cases because it is never
/// instantiated.
///
/// ```swift
/// let isOpaque = material.sort <= MaterialSort.opaque
/// ```
public enum MaterialSort {
    /// Mirrors and other portals.
    public static let portal: Float = 1

    /// The sky.
    public static let sky: Float = 2

    /// Opaque surfaces.
    public static let opaque: Float = 3

    /// Marks on walls.
    public static let decal: Float = 4

    /// Grates and ladders, whose edges may be blended.
    public static let seeThrough: Float = 5

    /// Banners.
    public static let banner: Float = 6

    /// Things drawn in front of a water surface.
    public static let underwater: Float = 8

    /// Effects that add light.
    public static let additive: Float = 10

    /// Things drawn over everything else.
    public static let nearest: Float = 16
}

/// The sky behind a surface (`skyParms_t`, `tr_local.h`).
///
/// A box far away and a box in front of the clouds can each have six images; the clouds themselves are the
/// material's stages. ``MaterialDefinition/sky`` holds it.
///
/// ```swift
/// for image in sky.outerBox { request(image) }
/// ```
public struct MaterialSky: Equatable, Sendable {
    /// What follows the box's name for each side, in the order of ``outerBox``: right, back, left, front, up, down.
    static let sideSuffixes = ["rt", "bk", "lf", "ft", "up", "dn"]

    /// The images of the far box in the order right, back, left, front, up, down, or none.
    public internal(set) var outerBox: [MaterialImage] = []

    /// The height of the clouds above the player, in world units.
    public internal(set) var cloudHeight: Float = 0

    /// The images of the near box in the order of ``outerBox``, or none.
    public internal(set) var innerBox: [MaterialImage] = []
}

/// The fog in a brush (`fogParms_t`, `tr_local.h`).
///
/// ``MaterialDefinition/fog`` holds it, and ``MapFog`` says where in the map it is.
///
/// ```swift
/// let density = 1 / max(fog.depthForOpaque, 1)
/// ```
public struct MaterialFog: Equatable, Sendable {
    /// The fog's red, green and blue, where 1 is full brightness.
    public internal(set) var colour: Vector3

    /// The distance in world units at which nothing is seen through the fog, or 0 when the script leaves it out.
    public internal(set) var depthForOpaque: Float = 0
}

/// The sun of a map (`tr.sunLight`, `tr.sunDirection`).
///
/// A sky's material gives it with `q3map_sun`. ``MaterialDefinition/sun`` holds it.
///
/// ```swift
/// let shade = max(normal.dot(sun.direction), 0)
/// ```
public struct MaterialSun: Equatable, Sendable {
    /// The red, green and blue of the light, whose length is its strength.
    public let light: Vector3

    /// The direction towards the sun.
    public let direction: Vector3
}

/// The part of a stage that was read before its material turned out to be unusable (`ParseStage`, `tr_shader.c`).
///
/// id's parser writes a stage's images, colour, alpha, coordinates and modifiers as it reads them, and works out
/// its blending, depth and alpha test only at the stage's closing brace. A stage that stops early therefore has
/// none of those: it neither blends nor writes depth. ``MaterialDefinition/unfinishedStage`` holds one.
///
/// ```swift
/// if let unfinished = definition.unfinishedStage, !unfinished.stage.images.isEmpty { draw(unfinished) }
/// ```
public struct UnfinishedStage: Equatable, Sendable {
    /// The stage as far as it was read.
    ///
    /// Its images, film, lightmap use, coordinates, modifiers, alpha and detail flag are what the script gave.
    /// Its colour counts only when ``hasColour`` is `true`. Its blending, alpha test and depth fields hold their
    /// defaults and mean nothing.
    public let stage: MaterialStage

    /// A Boolean value that indicates whether the script gave the stage a colour before it stopped
    /// (otherwise id's `CGEN_BAD`).
    public let hasColour: Bool

    /// The image the stage named that couldn't be found, or `nil` when the stage stopped for another reason.
    ///
    /// id's renderer looked for it, and said so, before it gave up on the material.
    public let missingImage: MaterialImage?
}
