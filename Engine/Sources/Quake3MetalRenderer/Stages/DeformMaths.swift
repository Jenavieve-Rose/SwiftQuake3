// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

/// The Swift reference of id's vertex deforms (`RB_DeformTessGeometry` and its helpers, `tr_shade_calc.c` and
/// `tr_shadows.c`), equal to id's C bit for bit.
///
/// A material's deforms run in order over a batch's vertices before any stage. Five move each vertex on its own
/// and run on the GPU in the planner (``DeformKernel``, fed a ``DeformProgram``): waves, normals, bulges, moves and
/// planar shadows. Three rebuild the batch's quads and run on the CPU: sprites, long sprites and text. The planner
/// runs every deform up to the last rebuilding one here, in id's order, and gives the rest to the GPU; the deform
/// trace runs all of them here.
///
/// ```swift
/// try DeformMaths.deform(
///     &vertices, indexes: &indexes, deforms: material.deforms[...], material: material.name, scene: scene,
///     notices: &notices)
/// ```
enum DeformMaths {
    /// `FUNCTABLE_SIZE / (M_PI * 2)` as a float, which turns a bulge's position into a sine table index.
    static let bulgeScale = Float(Double(WaveTables.size) / (Double.pi * 2))

    /// Returns `true` if a deform rebuilds the batch's quads rather than moving each vertex; otherwise, `false`.
    ///
    /// - Parameter deform: The deform.
    /// - Returns: Whether it runs only on the CPU.
    static func rebuildsGeometry(_ deform: MaterialDeform) -> Bool {
        switch deform {
        case .autosprite, .autosprite2, .text: true
        case .none, .wave, .normals, .bulge, .move, .projectionShadow: false
        }
    }

    /// Returns how many of a material's deforms run on the CPU: all of them up to the last that rebuilds quads.
    ///
    /// - Parameter deforms: The material's deforms, in order.
    /// - Returns: The number from the front; those after it run on the GPU.
    static func cpuCount(_ deforms: [MaterialDeform]) -> Int {
        (deforms.lastIndex(where: rebuildsGeometry) ?? -1) + 1
    }

    /// Runs deforms over a batch in order, as `RB_DeformTessGeometry` does.
    ///
    /// - Parameters:
    ///   - vertices: The batch's vertices, in the entity's space; changed in place, or replaced by rebuilt quads.
    ///   - indexes: The batch's triangles, three indexes each; replaced when quads are rebuilt.
    ///   - deforms: The deforms to run.
    ///   - material: The material's name, for messages.
    ///   - scene: The time, the viewer and the entity.
    ///   - notices: Where the warnings of a sprite batch that isn't whole quads are added.
    /// - Throws: `EngineError.drop` with id's message for a wave without a table.
    static func deform(
        _ vertices: inout [SurfaceVertex], indexes: inout [UInt32], deforms: ArraySlice<MaterialDeform>,
        material: String, scene: DeformScene, notices: inout [ConsoleNotice]
    ) throws(EngineError) {
        for deform in deforms {
            switch deform {
            case .autosprite:
                autosprite(&vertices, indexes: &indexes, material: material, scene: scene, notices: &notices)
            case .autosprite2:
                longSprite(&vertices, indexes: indexes, material: material, scene: scene, notices: &notices)
            case .text(let number):
                text(scene.text(number), vertices: &vertices, indexes: &indexes, scene: scene)
            case .none, .wave, .normals, .bulge, .move, .projectionShadow:
                let step = try VertexDeform(deform, material: material, scene: scene)
                for index in vertices.indices { step.apply(to: &vertices[index]) }
            }
        }
    }

    /// Returns the error id's `TableForFunc` stopped the game with for a wave without a table.
    ///
    /// - Parameters:
    ///   - wave: The wave.
    ///   - material: The material's name.
    /// - Returns: The error.
    static func invalidFunction(_ wave: MaterialWave, material: String) -> EngineError {
        .drop("TableForFunc called with invalid function '\(wave.functionNumber)' in shader '\(material)'\n")
    }
}

extension MaterialWave {
    /// Returns the number of the wave's table, as ``tableNumber(in:)`` does, naming the material by its name.
    ///
    /// - Parameter material: The material's name, for the error.
    /// - Returns: 0 sine, 1 square, 2 triangle, 3 sawtooth or 4 inverse sawtooth.
    /// - Throws: `EngineError.drop` for noise or no function, as id's `TableForFunc` did.
    func tableNumber(material: String) throws(EngineError) -> UInt32 {
        switch function {
        case .sine: 0
        case .square: 1
        case .triangle: 2
        case .sawtooth: 3
        case .inverseSawtooth: 4
        case .noise, nil: throw DeformMaths.invalidFunction(self, material: material)
        }
    }
}

/// One deform that moves each vertex on its own, with what it shares across the batch worked out once.
///
/// ``DeformMaths`` applies one to each vertex in turn, and ``DeformProgram`` packs the same numbers for the
/// kernel, so the CPU reference and the GPU start from equal values. The cases follow `RB_CalcDeformVertexes`,
/// `RB_CalcDeformNormals`, `RB_CalcBulgeVertexes`, `RB_CalcMoveVertexes` and `RB_ProjectionShadowDeform`.
///
/// ```swift
/// let step = try VertexDeform(.move(Vector3(0, 0, 8), wave), material: "m", scene: scene)
/// step.apply(to: &vertex)
/// ```
enum VertexDeform: Equatable {
    /// Nothing.
    case none

    /// Every vertex pushed along its normal by the same amount: a wave of frequency 0.
    case push(Float)

    /// Each vertex pushed along its normal by a wave whose phase moves with the vertex's position: the table
    /// (0 sine to 4 inverse sawtooth), the wave's base, amplitude, phase and frequency, the spread, and the
    /// material's time in seconds.
    case wave(table: UInt32, wave: SIMD4<Float>, spread: Float, time: Float)

    /// Each normal swayed by noise and renormalised: the amplitude, and the noise's time in cycles.
    case normals(amplitude: Float, noiseTime: Float)

    /// Each vertex pushed along its normal by a sine of its first texture coordinate: the width, the height, and
    /// the bulge's travel so far.
    case bulge(width: Float, height: Float, now: Float)

    /// Every vertex moved by the same vector.
    case move(Vector3)

    /// Each vertex flattened onto the ground along the light: the ground's direction in the entity's space, the
    /// ground's height under the entity, and the light's direction scaled by its slope.
    case shadow(ground: Vector3, distance: Float, light: Vector3)

    /// Works out a deform's shared values for a batch.
    ///
    /// - Parameters:
    ///   - deform: The deform; one that rebuilds quads is ``none``.
    ///   - material: The material's name, for the error.
    ///   - scene: The time, the view and the entity.
    /// - Throws: `EngineError.drop` with id's message for a wave whose function has no table.
    init(_ deform: MaterialDeform, material: String, scene: DeformScene) throws(EngineError) {
        switch deform {
        case .wave(let spread, let wave):
            let table = try wave.tableNumber(material: material)
            if wave.frequency == 0 {
                self = .push(StageMaths.waveValue(wave, time: scene.time) ?? 0)
            } else {
                self = .wave(table: table, wave: wave.packed, spread: spread, time: scene.time)
            }
        case .normals(let amplitude, let frequency):
            self = .normals(amplitude: amplitude, noiseTime: scene.time * frequency)
        case .bulge(let width, let height, let speed):
            self = .bulge(width: width, height: height, now: Float(scene.viewTime) * speed * 0.001)
        case .move(let vector, let wave):
            _ = try wave.tableNumber(material: material)
            self = .move(vector * (StageMaths.waveValue(wave, time: scene.time) ?? 0))
        case .projectionShadow:
            self = Self.shadow(scene)
        case .none, .autosprite, .autosprite2, .text:
            self = .none
        }
    }

    /// Returns the planar shadow's shared values (the set-up of `RB_ProjectionShadowDeform`, `tr_shadows.c`).
    ///
    /// The ground is the world's up in the entity's space. A light lower than 30 degrees above the ground is
    /// raised to it, so shadows never stretch too far or point up; id did that sum, and the slope's reciprocal,
    /// in double.
    ///
    /// - Parameter scene: The entity's orientation, light and ground height.
    /// - Returns: The deform.
    private static func shadow(_ scene: DeformScene) -> Self {
        let axis = scene.entityAxis
        let ground = Vector3(axis.forward.z, axis.left.z, axis.up.z)
        var direction = scene.lightDirection
        var slope = direction.dot(ground)
        if Double(slope) < 0.5 {
            let raise = 0.5 - Double(slope)
            direction = Vector3(
                Float(Double(direction.x) + Double(ground.x) * raise),
                Float(Double(direction.y) + Double(ground.y) * raise),
                Float(Double(direction.z) + Double(ground.z) * raise))
            slope = direction.dot(ground)
        }
        let reciprocal = Float(1.0 / Double(slope))
        return .shadow(
            ground: ground, distance: scene.entityOrigin.z - scene.shadowPlane, light: direction * reciprocal)
    }

    /// Moves one vertex, as id's loop does for each.
    ///
    /// - Parameter vertex: The vertex, changed in place.
    func apply(to vertex: inout SurfaceVertex) {
        let point = vertex.point
        let normal = vertex.direction
        switch self {
        case .none:
            return
        case .push(let scale):
            vertex.position = SIMD4(point + normal * scale, 1)
        case .wave(let table, let wave, let spread, let time):
            // WAVEVALUE with the vertex's offset added to the phase.
            let offset = (point.x + point.y + point.z) * spread
            let cycles = (wave.z + offset) + time * wave.w
            let scale = wave.x + WaveTables.shared.table(number: table)[StageMaths.tableIndex(cycles)] * wave.y
            vertex.position = SIMD4(point + normal * scale, 1)
        case .normals(let amplitude, let noiseTime):
            let scaled = point * Float(0.98)
            var swayed = normal
            swayed.x += amplitude * WaveTables.shared.spatialNoise(at: scaled, time: noiseTime)
            let besideY = Vector3(100 + scaled.x, scaled.y, scaled.z)
            let besideZ = Vector3(200 + scaled.x, scaled.y, scaled.z)
            swayed.y += amplitude * WaveTables.shared.spatialNoise(at: besideY, time: noiseTime)
            swayed.z += amplitude * WaveTables.shared.spatialNoise(at: besideZ, time: noiseTime)
            vertex.normal = SIMD4(swayed.approximatelyNormalized, 0)
        case .bulge(let width, let height, let now):
            let index = CConversion.truncated(DeformMaths.bulgeScale * (vertex.texture.x * width + now))
            let scale = WaveTables.shared.sine[Int(index & Int32(WaveTables.size - 1))] * height
            vertex.position = SIMD4(point + normal * scale, 1)
        case .move(let offset):
            vertex.position = SIMD4(point + offset, 1)
        case .shadow(let ground, let distance, let light):
            let height = point.dot(ground) + distance
            vertex.position = SIMD4(point - light * height, 1)
        }
    }
}
