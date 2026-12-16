// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Foundation

/// The Swift reference of the stage maths: each vertex's colour and texture coordinates for one stage
/// (`ComputeColors` and `ComputeTexCoords`, `tr_shade.c`, with `tr_shade_calc.c`).
///
/// The renderer works these out on the GPU with the `stageVertices` kernel of `Shaders/Stage.metal`. This is the
/// same arithmetic on the CPU, kept to prove the kernel and to follow id's code step by step: single precision
/// where id used `float`, double where its constants made C use `double`, truncation where it converted to
/// integers. It matches id's own code bit for bit (T9.4), and the kernel matches it within 1/255 and 10⁻⁴.
/// In a fog, a blending stage's colours fade by the fog's density (``FogMaths``), and ``fogPass(_:fog:)`` is the
/// pass that draws the fog itself.
///
/// ```swift
/// let outputs = try StageMaths.compute(stage, of: material, vertices: corners, scene: scene)
/// ```
public enum StageMaths {
    /// Returns every vertex of a stage with its colour and texture coordinates.
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: The material the stage belongs to, for its portal range and name.
    ///   - vertices: The surface's vertices.
    ///   - scene: The time, light, viewer and entity.
    /// - Returns: One output for each vertex, in order.
    /// - Throws: `EngineError.drop` for a wave whose function has no table, as id's `TableForFunc` did.
    public static func compute(
        _ stage: CompiledStage, of material: Material, vertices: [SurfaceVertex], scene: StageScene
    ) throws(EngineError) -> [StageVertex] {
        var outputs = Array(repeating: StageVertex(), count: vertices.count)
        try computeColours(stage, of: material, vertices: vertices, scene: scene, into: &outputs)
        if let fog = scene.fog, stage.fogAdjustment != .none {
            for index in vertices.indices {
                outputs[index].colour = FogMaths.faded(
                    outputs[index].colour, by: stage.fogAdjustment, at: fog.coordinates(of: vertices[index].point))
            }
        }
        try computeCoordinates(stage, of: material, vertices: vertices, scene: scene, into: &outputs)
        return outputs
    }

    /// Returns every vertex of the fog pass: the fog's colour, and its fog coordinates in the first texture
    /// (`RB_FogPass`, `tr_shade.c`).
    ///
    /// - Parameters:
    ///   - vertices: The batch's vertices.
    ///   - fog: The batch's fog.
    /// - Returns: One output for each vertex.
    public static func fogPass(_ vertices: [SurfaceVertex], fog: FogVectors) -> [StageVertex] {
        vertices.map { vertex in
            var output = StageVertex()
            output.colour = fog.colour
            output.texture0 = fog.coordinates(of: vertex.point)
            return output
        }
    }

    /// Fills in each vertex's colour and alpha (`ComputeColors`).
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: Its material.
    ///   - vertices: The surface's vertices.
    ///   - scene: The time, light, viewer and entity.
    ///   - outputs: The outputs, whose colours are replaced.
    /// - Throws: `EngineError.drop` for an alpha wave without a table.
    static func computeColours(
        _ stage: CompiledStage, of material: Material, vertices: [SurfaceVertex], scene: StageScene,
        into outputs: inout [StageVertex]
    ) throws(EngineError) {
        for index in vertices.indices {
            outputs[index].colour = try colour(stage, of: material, vertex: vertices[index], scene: scene)
        }
        let alphas = try alphas(stage, of: material, vertices: vertices, scene: scene)
        for (index, alpha) in alphas.enumerated() {
            if let alpha { outputs[index].colour.w = alpha }
        }
    }

    /// Returns one vertex's colour, alpha included, before the alpha generator (the `rgbGen` switch).
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: Its material, for the name in an error.
    ///   - vertex: The vertex.
    ///   - scene: The time, light, viewer and entity.
    /// - Returns: The colour.
    /// - Throws: `EngineError.drop` for a colour wave without a function.
    static func colour(
        _ stage: CompiledStage, of material: Material, vertex: SurfaceVertex, scene: StageScene
    ) throws(EngineError) -> SIMD4<UInt8> {
        let entity = scene.entity
        switch stage.colour {
        case .identity: return SIMD4(repeating: 255)
        case .identityLighting, nil: return SIMD4(repeating: scene.identityLightByte)
        case .lightingDiffuse: return diffuse(vertex, entity: entity)
        case .exactVertex: return vertex.colour
        case .constant(let rgb):
            // CGEN_CONST copies all four bytes; the fourth is alphaGen const's, or 0.
            if case .constant(let alpha) = stage.alpha { return SIMD4(rgb, alpha) }
            return SIMD4(rgb, 0)
        case .vertex:
            guard scene.identityLight != 1 else { return vertex.colour }
            let scale = scene.identityLight
            let rgb = SIMD3(
                CConversion.byte(Float(vertex.colour.x) * scale), CConversion.byte(Float(vertex.colour.y) * scale),
                CConversion.byte(Float(vertex.colour.z) * scale))
            return SIMD4(rgb, vertex.colour.w)
        case .oneMinusVertex:
            // Alpha is left as it was, which the capture starts at 0.
            let inverse = SIMD3(255 - vertex.colour.x, 255 - vertex.colour.y, 255 - vertex.colour.z)
            guard scene.identityLight != 1 else { return SIMD4(inverse, 0) }
            let scale = scene.identityLight
            let rgb = SIMD3(
                CConversion.byte(Float(inverse.x) * scale), CConversion.byte(Float(inverse.y) * scale),
                CConversion.byte(Float(inverse.z) * scale))
            return SIMD4(rgb, 0)
        case .wave(let wave):
            let glow: Float
            if wave.function == .noise {
                glow =
                    wave.base + WaveTables.shared.noise(at: (scene.time + wave.phase) * wave.frequency) * wave.amplitude
            } else if let value = waveValue(wave, time: scene.time) {
                glow = value * scene.identityLight
            } else {
                throw invalidFunction(wave, in: material)
            }
            let level = CConversion.byte(255 * min(max(glow, 0), 1))
            return SIMD4(level, level, level, 255)
        case .entity: return entity.colour
        case .oneMinusEntity: return SIMD4(repeating: 255) &- entity.colour
        }
    }

    /// Returns each vertex's alpha from the stage's alpha generator, or `nil` where the colour's alpha stays
    /// (the `alphaGen` switch).
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: Its material, for the portal range.
    ///   - vertices: The surface's vertices.
    ///   - scene: The time, light, viewer and entity.
    /// - Returns: The alphas, one for each vertex.
    /// - Throws: `EngineError.drop` for a wave without a table.
    static func alphas(
        _ stage: CompiledStage, of material: Material, vertices: [SurfaceVertex], scene: StageScene
    ) throws(EngineError) -> [UInt8?] {
        let count = vertices.count
        switch stage.alpha {
        case .skip: return Array(repeating: nil, count: count)
        case .identity:
            let keeps = stage.colour == .identity || (stage.colour == .vertex && scene.identityLight == 1)
            return Array(repeating: keeps ? nil : 255, count: count)
        case .constant(let alpha): return Array(repeating: alpha, count: count)
        case .wave(let wave):
            guard let value = waveValue(wave, time: scene.time) else { throw invalidFunction(wave, in: material) }
            let alpha = CConversion.byte(255 * min(max(value, 0), 1))
            return Array(repeating: alpha, count: count)
        case .lightingSpecular: return vertices.map { specular($0, viewOrigin: scene.viewOrigin) }
        case .entity: return Array(repeating: scene.entity.colour.w, count: count)
        case .oneMinusEntity: return Array(repeating: 255 - scene.entity.colour.w, count: count)
        case .vertex: return vertices.map(\.colour.w)
        case .oneMinusVertex: return vertices.map { 255 - $0.colour.w }
        case .portal:
            return vertices.map { vertex in
                let distance = (vertex.point - scene.worldViewOrigin).length / material.portalRange
                if distance < 0 { return 0 }
                if distance > 1 { return 255 }
                return CConversion.byte(distance * 255)
            }
        }
    }

    /// Returns the error id's `TableForFunc` stopped the game with for a wave without a table.
    ///
    /// - Parameters:
    ///   - wave: The wave.
    ///   - material: The material, whose name the message gives.
    /// - Returns: The error.
    static func invalidFunction(_ wave: MaterialWave, in material: Material) -> EngineError {
        .drop("TableForFunc called with invalid function '\(wave.functionNumber)' in shader '\(material.name)'\n")
    }

    /// Returns a wave's value at a time, or `nil` when its function has no table (`EvalWaveForm`).
    ///
    /// - Parameters:
    ///   - wave: The wave.
    ///   - time: The material's time in seconds.
    /// - Returns: `base + table[(phase + time × frequency) × 1024] × amplitude`, the index truncated and wrapped.
    static func waveValue(_ wave: MaterialWave, time: Float) -> Float? {
        guard let table = WaveTables.shared.table(for: wave.function) else { return nil }
        return wave.base + table[tableIndex(wave.phase + time * wave.frequency)] * wave.amplitude
    }

    /// Returns the table entry for a position in cycles: truncated after scaling to the table, then wrapped.
    ///
    /// - Parameter cycles: The position, in whole cycles and fractions.
    /// - Returns: An index from 0 to 1,023.
    static func tableIndex(_ cycles: Float) -> Int {
        Int(CConversion.truncated(cycles * Float(WaveTables.size)) & Int32(WaveTables.size - 1))
    }

    /// Returns a vertex lit by the entity's light (`RB_CalcDiffuseColor`).
    ///
    /// - Parameters:
    ///   - vertex: The vertex.
    ///   - entity: The entity, with its light.
    /// - Returns: The colour, alpha 255.
    static func diffuse(_ vertex: SurfaceVertex, entity: StageEntity) -> SIMD4<UInt8> {
        let incoming = vertex.direction.dot(entity.lightDirection)
        if incoming <= 0 { return entity.ambientColour }
        func channel(_ ambient: Float, _ directed: Float) -> UInt8 {
            UInt8(truncatingIfNeeded: min(CConversion.truncated(ambient + incoming * directed), 255))
        }
        return SIMD4(
            channel(entity.ambientLight.x, entity.directedLight.x),
            channel(entity.ambientLight.y, entity.directedLight.y),
            channel(entity.ambientLight.z, entity.directedLight.z), 255)
    }

    /// The light the specular highlight is worked out from, fixed in id's code (`lightOrigin`).
    static let specularLight = Vector3(-960, 1980, 96)

    /// Returns a vertex's highlight as an alpha (`RB_CalcSpecularAlpha`).
    ///
    /// - Parameters:
    ///   - vertex: The vertex.
    ///   - viewOrigin: The viewer, in the vertex's space.
    /// - Returns: The highlight's strength, 0 to 255.
    static func specular(_ vertex: SurfaceVertex, viewOrigin: Vector3) -> UInt8 {
        let normal = vertex.direction
        let lightDirection = (specularLight - vertex.point).normalizedFast
        let d = normal.dot(lightDirection)
        let reflected = normal * 2 * d - lightDirection
        let viewer = viewOrigin - vertex.point
        let inverseLength = viewer.dot(viewer).approximateReciprocalSquareRoot
        var l = reflected.dot(viewer) * inverseLength
        if l < 0 { return 0 }
        l *= l
        l *= l
        return UInt8(truncatingIfNeeded: min(CConversion.truncated(l * 255), 255))
    }
}

extension Vector3 {
    /// The vector scaled to about unit length with id's fast inverse square root (`VectorNormalizeFast`,
    /// `q_math.c`).
    var normalizedFast: Vector3 { self * dot(self).approximateReciprocalSquareRoot }
}

extension MaterialWave {
    /// The function's number in id's `genFunc_t`, which its errors print.
    var functionNumber: Int {
        switch function {
        case nil: 0
        case .sine: 1
        case .square: 2
        case .triangle: 3
        case .sawtooth: 4
        case .inverseSawtooth: 5
        case .noise: 6
        }
    }
}
