// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// One deform that moves each vertex on its own, packed for the `deformVertices` kernel.
///
/// The Swift mirror of `DeformStep` in `Shaders/ShaderTypes.h`, 48 bytes; the layout test (T9.5, A11.3) checks
/// every offset. ``kind`` and what ``values`` and ``more`` hold follow ``VertexDeform``'s cases:
/// - 0, nothing.
/// - 1, push: the distance in `values.x`.
/// - 2, wave: base, amplitude, phase and frequency in `values`, the spread in `more.x`, the time in `more.y`.
/// - 3, normals: the amplitude in `values.x`, the noise's time in `values.y`.
/// - 4, bulge: width, height and travel in `values.xyz`.
/// - 5, move: the offset in `values.xyz`.
/// - 6, planar shadow: the ground in `values.xyz`, its distance in `values.w`, the scaled light in `more.xyz`.
///
/// ```swift
/// let step = DeformStep(try VertexDeform(deform, material: material.name, scene: scene))
/// ```
struct DeformStep: BitwiseCopyable, Sendable {
    /// The deform's first four numbers, by kind.
    var values = SIMD4<Float>.zero

    /// The deform's other numbers, by kind.
    var more = SIMD4<Float>.zero

    /// The kind, 0 to 6.
    var kind: UInt32 = 0

    /// A wave's table: 0 sine to 4 inverse sawtooth.
    var table: UInt32 = 0

    /// Unused, to keep the size a multiple of 16.
    var padding = SIMD2<UInt32>.zero

    /// Packs a deform.
    ///
    /// - Parameter deform: The deform, its batch-wide values worked out.
    init(_ deform: VertexDeform) {
        switch deform {
        case .none: break
        case .push(let scale):
            kind = 1
            values.x = scale
        case .wave(let table, let wave, let spread, let time):
            kind = 2
            self.table = table
            values = wave
            more = SIMD4(spread, time, 0, 0)
        case .normals(let amplitude, let noiseTime):
            kind = 3
            values = SIMD4(amplitude, noiseTime, 0, 0)
        case .bulge(let width, let height, let now):
            kind = 4
            values = SIMD4(width, height, now, 0)
        case .move(let offset):
            kind = 5
            values = SIMD4(offset, 0)
        case .shadow(let ground, let distance, let light):
            kind = 6
            values = SIMD4(ground, distance)
            more = SIMD4(light, 0)
        }
    }
}

/// A batch's vertex deforms, in id's order, for the `deformVertices` kernel.
///
/// The Swift mirror of `DeformProgram` in `Shaders/ShaderTypes.h`, 160 bytes. The planner makes one for each batch
/// whose material moves vertices after any deform that rebuilds quads (``DeformMaths/cpuCount(_:)``); the kernel
/// runs before the batch's stages, in place over its vertices.
///
/// ```swift
/// let program = try DeformProgram(
///     material.deforms[cpuCount...], material: material.name, scene: scene, vertexCount: count)
/// ```
struct DeformProgram: BitwiseCopyable, Sendable {
    /// The deforms; those from ``stepCount`` on are unused.
    var steps = InlineArray<3, DeformStep>(repeating: DeformStep(.none))

    /// The number of deforms, 1 to 3.
    var stepCount: UInt32 = 0

    /// The number of vertices; threads past it do nothing.
    var vertexCount: UInt32

    /// Unused, to keep the size a multiple of 16.
    var padding = SIMD2<UInt32>.zero

    /// Packs up to three deforms; any past the third are dropped, as id's parser keeps three.
    ///
    /// - Parameters:
    ///   - deforms: The deforms that move each vertex.
    ///   - material: The material's name, for the error.
    ///   - scene: The time, the view and the entity.
    ///   - vertexCount: The batch's vertices.
    /// - Throws: `EngineError.drop` with id's message for a wave without a table.
    init(
        _ deforms: ArraySlice<MaterialDeform>, material: String, scene: DeformScene, vertexCount: Int
    ) throws(EngineError) {
        self.vertexCount = UInt32(vertexCount)
        for deform in deforms.prefix(3) {
            steps[Int(stepCount)] = DeformStep(try VertexDeform(deform, material: material, scene: scene))
            stepCount += 1
        }
    }
}
