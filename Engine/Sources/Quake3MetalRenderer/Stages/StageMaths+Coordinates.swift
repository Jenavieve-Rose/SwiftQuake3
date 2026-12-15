// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension StageMaths {
    /// Fills in each vertex's texture coordinates for both bundles (`ComputeTexCoords`).
    ///
    /// A bundle without coordinates (`TCGEN_BAD`), which includes a missing second bundle, ends the work: that
    /// bundle and any after it keep what they had.
    ///
    /// - Parameters:
    ///   - stage: The stage.
    ///   - material: Its material, for the name in an error.
    ///   - vertices: The surface's vertices.
    ///   - scene: The time, viewer and entity.
    ///   - outputs: The outputs, whose coordinates are replaced.
    /// - Throws: `EngineError.drop` for a stretch whose wave has no table.
    static func computeCoordinates(
        _ stage: CompiledStage, of material: Material, vertices: [SurfaceVertex], scene: StageScene,
        into outputs: inout [StageVertex]
    ) throws(EngineError) {
        for (number, bundle) in [stage.bundle, stage.secondBundle].enumerated() {
            guard let bundle, let coordinates = bundle.coordinates else { return }
            var points = vertices.map { generated(coordinates, vertex: $0, viewOrigin: scene.viewOrigin) }
            for modifier in bundle.modifiers {
                if case .none = modifier { break }
                try modify(&points, by: modifier, vertices: vertices, scene: scene, material: material)
            }
            for index in outputs.indices {
                if number == 0 {
                    outputs[index].texture0 = points[index]
                } else {
                    outputs[index].texture1 = points[index]
                }
            }
        }
    }

    /// Returns a vertex's coordinates before modifiers (the `tcGen` switch).
    ///
    /// - Parameters:
    ///   - coordinates: Where the coordinates come from.
    ///   - vertex: The vertex.
    ///   - viewOrigin: The viewer, for environment maps.
    /// - Returns: The coordinates.
    static func generated(_ coordinates: TextureCoordinates, vertex: SurfaceVertex, viewOrigin: Vector3) -> SIMD2<Float>
    {
        switch coordinates {
        case .surface: return vertex.texture
        case .lightmap: return vertex.lightmap
        case .vectors(let s, let t): return SIMD2(vertex.point.dot(s), vertex.point.dot(t))
        case .environment:
            // RB_CalcEnvironmentTexCoords: the halves are double constants, so C works in double.
            let viewer = (viewOrigin - vertex.point).normalizedFast
            let normal = vertex.direction
            let d = normal.dot(viewer)
            let reflected = normal * 2 * d - viewer
            return SIMD2(Float(0.5 + Double(reflected.y) * 0.5), Float(0.5 - Double(reflected.z) * 0.5))
        }
    }

    /// Applies one texture modifier to every vertex's coordinates (the `tcMod` switch).
    ///
    /// - Parameters:
    ///   - points: The coordinates, changed in place.
    ///   - modifier: The modifier; not `.none`.
    ///   - vertices: The surface's vertices, for turbulence.
    ///   - scene: The time and entity.
    ///   - material: The material, for the name in an error.
    /// - Throws: `EngineError.drop` for a stretch whose wave has no table.
    static func modify(
        _ points: inout [SIMD2<Float>], by modifier: TextureModifier, vertices: [SurfaceVertex], scene: StageScene,
        material: Material
    ) throws(EngineError) {
        let time = scene.time
        switch modifier {
        case .none: break
        case .turbulence(let wave): turbulence(&points, wave: wave, vertices: vertices, time: time)
        case .entityTranslate: scroll(&points, speed: scene.entity.textureScroll, time: time)
        case .scroll(let speed): scroll(&points, speed: speed, time: time)
        case .scale(let scale): points = points.map { $0 * scale }
        case .stretch(let wave):
            guard let value = waveValue(wave, time: time) else { throw invalidFunction(wave, in: material) }
            let p = 1 / value
            let offset: Float = 0.5 - 0.5 * p
            transform(&points, row0: SIMD2(p, 0), row1: SIMD2(0, p), translation: SIMD2(offset, offset))
        case .transform(let row0, let row1, let translation):
            transform(&points, row0: row0, row1: row1, translation: translation)
        case .rotate(let speed): rotate(&points, degreesPerSecond: speed, time: time)
        }
    }

    /// Moves each vertex's coordinates by the sine table at its position (`RB_CalcTurbulentTexCoords`).
    ///
    /// The position's scale, `1.0/128 * 0.125`, is a double constant, so C finds the table index in double.
    ///
    /// - Parameters:
    ///   - points: The coordinates.
    ///   - wave: The wave: its amplitude, phase and frequency.
    ///   - vertices: The vertices.
    ///   - time: The material's time.
    static func turbulence(_ points: inout [SIMD2<Float>], wave: MaterialWave, vertices: [SurfaceVertex], time: Float) {
        let now = wave.phase + time * wave.frequency
        let sine = WaveTables.shared.sine
        let size = Double(WaveTables.size)
        let mask = Int32(WaveTables.size - 1)
        for index in points.indices {
            let position = vertices[index].point
            let sIndex = CConversion.truncated(
                (Double(position.x + position.z) * 1.0 / 128 * 0.125 + Double(now)) * size)
            let tIndex = CConversion.truncated((Double(position.y) * 1.0 / 128 * 0.125 + Double(now)) * size)
            points[index].x += sine[Int(sIndex & mask)] * wave.amplitude
            points[index].y += sine[Int(tIndex & mask)] * wave.amplitude
        }
    }

    /// Moves every vertex's coordinates by a speed times the time, keeping only the fraction (`RB_CalcScrollTexCoords`).
    ///
    /// - Parameters:
    ///   - points: The coordinates.
    ///   - speed: The speed in images a second.
    ///   - time: The material's time.
    static func scroll(_ points: inout [SIMD2<Float>], speed: SIMD2<Float>, time: Float) {
        let moved = speed * time
        // C's floor works in double.
        let fraction = SIMD2(
            Float(Double(moved.x) - Double(moved.x).rounded(.down)),
            Float(Double(moved.y) - Double(moved.y).rounded(.down)))
        points = points.map { $0 + fraction }
    }

    /// Multiplies every vertex's coordinates by a matrix and moves them (`RB_CalcTransformTexCoords`).
    ///
    /// - Parameters:
    ///   - points: The coordinates.
    ///   - row0: `matrix[0]`: what *s* contributes to the new *s* and *t*.
    ///   - row1: `matrix[1]`: what *t* contributes.
    ///   - translation: What is added.
    static func transform(
        _ points: inout [SIMD2<Float>], row0: SIMD2<Float>, row1: SIMD2<Float>, translation: SIMD2<Float>
    ) {
        points = points.map { point in
            SIMD2(
                point.x * row0.x + point.y * row1.x + translation.x,
                point.x * row0.y + point.y * row1.y + translation.y)
        }
    }

    /// Turns every vertex's coordinates about the image's centre (`RB_CalcRotateTexCoords`).
    ///
    /// The angle picks entries of the sine table; the translation's halves are double constants.
    ///
    /// - Parameters:
    ///   - points: The coordinates.
    ///   - degreesPerSecond: The speed of turning.
    ///   - time: The material's time.
    static func rotate(_ points: inout [SIMD2<Float>], degreesPerSecond: Float, time: Float) {
        let degrees = -degreesPerSecond * time
        let index = CConversion.truncated(degrees * (Float(WaveTables.size) / 360))
        let mask = Int32(WaveTables.size - 1)
        let sine = WaveTables.shared.sine[Int(index & mask)]
        let cosine = WaveTables.shared.sine[Int((index &+ Int32(WaveTables.size / 4)) & mask)]
        let (s, c) = (Double(sine), Double(cosine))
        let translation = SIMD2(Float(0.5 - 0.5 * c + 0.5 * s), Float(0.5 - 0.5 * s - 0.5 * c))
        transform(&points, row0: SIMD2(cosine, sine), row1: SIMD2(-sine, cosine), translation: translation)
    }
}
