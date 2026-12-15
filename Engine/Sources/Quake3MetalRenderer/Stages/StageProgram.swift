// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// Everything the stage kernel needs for one stage of one draw: the stage's generators and the scene.
///
/// The Swift mirror of `StageProgram` in `Shaders/ShaderTypes.h`, 512 bytes; the layout test (T9.5) checks every
/// offset. The colour kinds are 0 identity, 1 identity lighting (and a stage without one), 2 diffuse lighting,
/// 3 exact vertex, 4 constant, 5 vertex, 6 one minus vertex, 7 wave, 8 noise, 9 entity and 10 one minus entity.
/// The alpha kinds are 0 keep the colour's alpha, 1 opaque, 2 constant, 3 wave, 4 specular, 5 entity, 6 one minus
/// entity, 7 vertex, 8 one minus vertex and 9 portal. id's special cases (which alpha generators leave the colour's
/// alpha) are settled here, so the kernel only follows the numbers.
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
        let entity = scene.entity
        viewOrigin = SIMD4(scene.viewOrigin, 0)
        worldViewOrigin = SIMD4(scene.worldViewOrigin, 0)
        ambientLight = SIMD4(entity.ambientLight, 0)
        directedLight = SIMD4(entity.directedLight, 0)
        lightDirection = SIMD4(entity.lightDirection, 0)
        entityScroll = entity.textureScroll
        time = scene.time
        identityLight = scene.identityLight
        portalRange = material.portalRange
        entityColour = entity.colour
        self.vertexCount = UInt32(vertexCount)
        try packColour(stage, material: material)
        try packAlpha(stage, material: material, scene: scene)
        let first = try StageBundle(stage.bundle, material: material)
        bundles[0] = first
        if first.coordinates != 0 { bundles[1] = try StageBundle(stage.secondBundle, material: material) }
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
