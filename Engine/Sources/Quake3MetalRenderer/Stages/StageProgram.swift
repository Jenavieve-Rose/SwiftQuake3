// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// Everything the stage kernel needs for one stage of one draw: the stage's generators and the scene.
///
/// The Swift mirror of `StageProgram` in `Shaders/ShaderTypes.h`, 576 bytes; the layout test (T9.5) checks every
/// offset. The colour kinds are 0 identity, 1 identity lighting (and a stage without one), 2 diffuse lighting,
/// 3 exact vertex, 4 constant, 5 vertex, 6 one minus vertex, 7 wave, 8 noise, 9 entity and 10 one minus entity.
/// The alpha kinds are 0 keep the colour's alpha, 1 opaque, 2 constant, 3 wave, 4 specular, 5 entity, 6 one minus
/// entity, 7 vertex, 8 one minus vertex and 9 portal. id's special cases (which alpha generators leave the colour's
/// alpha) are settled here, so the kernel only follows the numbers. The fog kinds are 0 none, 1 fade the colour,
/// 2 fade colour and alpha, 3 fade the alpha and 4 the fog pass (``fogPass(fog:scene:vertexCount:)``).
///
/// ```swift
/// let program = try StageProgram(stage, of: material, scene: scene, vertexCount: vertices.count)
/// ```
public struct StageProgram: BitwiseCopyable, Sendable {
    /// The colour wave's base, amplitude, phase and frequency.
    var colourWave: SIMD4<Float> = .zero

    /// The alpha wave's base, amplitude, phase and frequency.
    var alphaWave: SIMD4<Float> = .zero

    /// The viewer in the entity's space; *w* unused.
    var viewOrigin: SIMD4<Float>

    /// The viewer in the world, for portals.
    var worldViewOrigin: SIMD4<Float>

    /// The entity's light from every side, 0 to 255 each.
    var ambientLight: SIMD4<Float>

    /// The entity's light from ``lightDirection``.
    var directedLight: SIMD4<Float>

    /// Where that light comes from, of unit length.
    var lightDirection: SIMD4<Float>

    /// How far `tcMod entityTranslate` moves the image, in images a second.
    var entityScroll: SIMD2<Float>

    /// The material's time in seconds.
    var time: Float

    /// The light scale, 1 / 2^`r_overBrightBits`.
    var identityLight: Float

    /// The distance at which a portal is opaque.
    var portalRange: Float

    /// The colour generator, 0 to 10.
    var colourKind: UInt32 = 1

    /// The colour wave's table, 0 sine to 4 inverse sawtooth.
    var colourFunction: UInt32 = 0

    /// The alpha generator, 0 to 9.
    var alphaKind: UInt32 = 0

    /// The alpha wave's table.
    var alphaFunction: UInt32 = 0

    /// The constant colour in red, green and blue, and the constant alpha in alpha (`constantColor`).
    var constantColour: SIMD4<UInt8> = .zero

    /// The entity's colour.
    var entityColour: SIMD4<UInt8>

    /// The number of vertices; threads past it do nothing.
    var vertexCount: UInt32

    /// The two textures' coordinates.
    var bundles = InlineArray<2, StageBundle>(repeating: StageBundle())

    /// The fog's distance vector (``FogVectors/distance``).
    var fogDistance: SIMD4<Float> = .zero

    /// The fog's depth vector (``FogVectors/depth``).
    var fogDepth: SIMD4<Float> = .zero

    /// The fog's colour.
    var fogColour: SIMD4<UInt8> = .zero

    /// The viewer's depth under the fog's surface (``FogVectors/eyeDepth``).
    var fogEyeDepth: Float = 1

    /// What fog does to the stage, 0 to 4.
    var fogKind: UInt32 = 0

    /// 1 when the stage's fragments work out the fog at each pixel (``FogMode/isPerPixel``), so the kernel leaves
    /// the colour unfaded and the fog pass's coordinates unset; 0 for id's fog at each vertex.
    var fogPerPixel: UInt32 = 0

    /// Packs a stage and its scene.
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: The material it belongs to.
    ///   - scene: The time, light, viewer and entity.
    ///   - vertexCount: The number of vertices the kernel works on.
    /// - Throws: `EngineError.drop` for a wave without a table, with id's `TableForFunc` message, or for more
    ///   modifiers than a bundle holds.
    public init(
        _ stage: CompiledStage, of material: Material, scene: StageScene, vertexCount: Int
    ) throws(EngineError) {
        self.init(scene: scene, vertexCount: vertexCount, portalRange: material.portalRange)
        try packColour(stage, material: material)
        try packAlpha(stage, material: material, scene: scene)
        let first = try StageBundle(stage.bundle, material: material)
        bundles[0] = first
        if first.coordinates != 0 { bundles[1] = try StageBundle(stage.secondBundle, material: material) }
        if let fog = scene.fog {
            setFog(fog)
            switch stage.fogAdjustment {
            case .none: fogKind = 0
            case .modulateRGB: fogKind = 1
            case .modulateRGBA: fogKind = 2
            case .modulateAlpha: fogKind = 3
            }
        }
    }

    /// Packs the fog pass of a batch (`RB_FogPass`): each vertex gets the fog's colour and its fog coordinates.
    ///
    /// ```swift
    /// let program = StageProgram.fogPass(fog: fog, scene: scene, vertexCount: vertices.count)
    /// ```
    ///
    /// - Parameters:
    ///   - fog: The batch's fog.
    ///   - scene: The scene, for the parts of the program the pass ignores.
    ///   - vertexCount: The number of vertices.
    /// - Returns: The program.
    public static func fogPass(fog: FogVectors, scene: StageScene, vertexCount: Int) -> StageProgram {
        var program = StageProgram(scene: scene, vertexCount: vertexCount, portalRange: 0)
        program.setFog(fog)
        program.fogKind = 4
        return program
    }

    /// Packs a pass whose every vertex has one colour, as id drew with `qglColor` and the white image: volume
    /// shadows, their darkening and flares' tests.
    ///
    /// ```swift
    /// let program = StageProgram.constant(SIMD4(153, 153, 153, 255), scene: scene, vertexCount: 4)
    /// ```
    ///
    /// - Parameters:
    ///   - colour: The colour and alpha, 0 to 255 each.
    ///   - scene: The scene, for the parts of the program the pass ignores.
    ///   - vertexCount: The number of vertices.
    /// - Returns: The program.
    static func constant(_ colour: SIMD4<UInt8>, scene: StageScene, vertexCount: Int) -> StageProgram {
        var program = StageProgram(scene: scene, vertexCount: vertexCount, portalRange: 0)
        program.colourKind = 4
        program.alphaKind = 2
        program.constantColour = colour
        return program
    }

    /// Creates a program with the scene's numbers and every generator at its default.
    ///
    /// - Parameters:
    ///   - scene: The time, light, viewer and entity.
    ///   - vertexCount: The number of vertices.
    ///   - portalRange: The material's portal range.
    private init(scene: StageScene, vertexCount: Int, portalRange: Float) {
        let entity = scene.entity
        viewOrigin = SIMD4(scene.viewOrigin, 0)
        worldViewOrigin = SIMD4(scene.worldViewOrigin, 0)
        ambientLight = SIMD4(entity.ambientLight, 0)
        directedLight = SIMD4(entity.directedLight, 0)
        lightDirection = SIMD4(entity.lightDirection, 0)
        entityScroll = entity.textureScroll
        time = scene.time
        identityLight = scene.identityLight
        self.portalRange = portalRange
        entityColour = entity.colour
        self.vertexCount = UInt32(vertexCount)
    }

    /// Copies a fog's vectors and colour into the program.
    ///
    /// - Parameter fog: The fog.
    private mutating func setFog(_ fog: FogVectors) {
        fogDistance = fog.distance
        fogDepth = fog.depth
        fogColour = fog.colour
        fogEyeDepth = fog.eyeDepth
    }

    /// Sets the colour generator's numbers (the `rgbGen` switch of `ComputeColors`).
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: The material, for the name in an error.
    /// - Throws: `EngineError.drop` for a wave without a table.
    private mutating func packColour(_ stage: CompiledStage, material: Material) throws(EngineError) {
        switch stage.colour {
        case .identity: colourKind = 0
        case .identityLighting, nil: colourKind = 1
        case .lightingDiffuse: colourKind = 2
        case .exactVertex: colourKind = 3
        case .constant(let rgb):
            colourKind = 4
            // CGEN_CONST copies all four bytes of constantColor; alphaGen const sets the fourth.
            constantColour = SIMD4(rgb, 0)
        case .vertex: colourKind = 5
        case .oneMinusVertex: colourKind = 6
        case .wave(let wave):
            colourWave = wave.packed
            if wave.function == .noise {
                colourKind = 8
            } else {
                colourKind = 7
                colourFunction = try wave.tableNumber(in: material)
            }
        case .entity: colourKind = 9
        case .oneMinusEntity: colourKind = 10
        }
    }

    /// Sets the alpha generator's numbers (the `alphaGen` switch of `ComputeColors`).
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: The material, for the name in an error.
    ///   - scene: The scene, for the light scale that decides whether `alphaGen identity` does anything.
    /// - Throws: `EngineError.drop` for a wave without a table.
    private mutating func packAlpha(
        _ stage: CompiledStage, material: Material, scene: StageScene
    ) throws(EngineError) {
        switch stage.alpha {
        case .skip: alphaKind = 0
        case .identity:
            let keeps = stage.colour == .identity || (stage.colour == .vertex && scene.identityLight == 1)
            alphaKind = keeps ? 0 : 1
        case .constant(let alpha):
            alphaKind = 2
            constantColour.w = alpha
        case .wave(let wave):
            alphaKind = 3
            alphaWave = wave.packed
            alphaFunction = try wave.tableNumber(in: material)
        case .lightingSpecular: alphaKind = 4
        case .entity: alphaKind = 5
        case .oneMinusEntity: alphaKind = 6
        case .vertex: alphaKind = 7
        case .oneMinusVertex: alphaKind = 8
        case .portal: alphaKind = 9
        }
    }
}

extension MaterialWave {
    /// The wave's base, amplitude, phase and frequency, as the kernel reads them.
    var packed: SIMD4<Float> { SIMD4(base, amplitude, phase, frequency) }

    /// Returns the number of the wave's table in the kernel's buffer.
    ///
    /// - Parameter material: The material, for the name in an error.
    /// - Returns: 0 sine, 1 square, 2 triangle, 3 sawtooth or 4 inverse sawtooth.
    /// - Throws: `EngineError.drop` for noise or no function, as id's `TableForFunc` did.
    func tableNumber(in material: Material) throws(EngineError) -> UInt32 {
        switch function {
        case .sine: 0
        case .square: 1
        case .triangle: 2
        case .sawtooth: 3
        case .inverseSawtooth: 4
        case .noise, nil: throw StageMaths.invalidFunction(self, in: material)
        }
    }
}
