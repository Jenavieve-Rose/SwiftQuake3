// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Foundation

/// A mesh model the renderer draws: its levels of detail, finest first, and the materials its surfaces name
/// (`model_t` of type `MOD_MESH`, `tr_model.c`).
///
/// A model has one to three levels. As in id, a level whose own file is missing repeats the next coarser one, so
/// ``levels`` always holds as many models as the level choice can pick.
///
/// ```swift
/// let finest = mesh.levels[0]
/// let material = mesh.materials[0][surface][skinNumber % mesh.materials[0][surface].count]
/// ```
public struct MeshModel: Sendable {
    /// The name the model was registered with.
    public let name: String

    /// The levels, the finest first (`md3[0]` to `md3[numLods - 1]`).
    public let levels: [MD3Model]

    /// For each level, each surface's materials in the file's order: the material found for each name, or
    /// ``MaterialRegistry/defaultMaterial`` for a name that made a default one (`shaderIndex`).
    public let materials: [[[MaterialHandle]]]

    /// For each level, the level whose file it was read from: itself, or the coarser level it repeats.
    public let sources: [Int]

    /// The bytes id's renderer kept for the model: the sum of each file read's size as its header gives it
    /// (`dataSize`, the `ofsEnd` of each level `R_LoadMD3` read), which `modellist` prints.
    public let dataSize: Int

    /// Creates a model from levels already read.
    ///
    /// - Parameters:
    ///   - name: The registered name.
    ///   - levels: The levels, finest first.
    ///   - materials: Each level's surfaces' materials.
    ///   - sources: For each level, the level whose file it repeats, or itself.
    ///   - dataSize: The size of the files read, in bytes, or 0 when it isn't known.
    public init(
        name: String, levels: [MD3Model], materials: [[[MaterialHandle]]], sources: [Int], dataSize: Int = 0
    ) {
        self.name = name
        self.levels = levels
        self.materials = materials
        self.sources = sources
        self.dataSize = dataSize
    }

    /// The number of different levels, as `modellist` counts them: 1, and 1 more for each level that isn't the
    /// one before it again (`R_Modellist_f`, `tr_model.c`).
    public var distinctLevelCount: Int {
        1 + sources.indices.dropFirst().filter { sources[$0] != sources[$0 - 1] }.count
    }

    /// The finest level, which tags, bounds and frame checks read (`md3[0]`).
    public var finest: MD3Model { levels[0] }

    /// Returns a tag between two frames, its axes normalised (`R_LerpTag`, `tr_model.c`).
    ///
    /// Each component is `start × (1 − fraction) + end × fraction`, each product rounded before the sum, as id's C
    /// did.
    ///
    /// ```swift
    /// let (hand, isFound) = mesh.interpolatedTag("tag_weapon", from: 3, to: 4, fraction: 0.25)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The tag's name, compared exactly.
    ///   - startFrame: The frame at fraction 0; past the last frame it is the last.
    ///   - endFrame: The frame at fraction 1; past the last frame it is the last.
    ///   - fraction: How far from the start frame to the end frame.
    /// - Returns: The tag, and whether both frames have it; without it, the origin and identity axes.
    public func interpolatedTag(_ name: String, from startFrame: Int, to endFrame: Int, fraction: Float)
        -> (origin: Vector3, axis: Axis, isFound: Bool)
    {
        guard let start = finest.tag(named: name, frame: startFrame),
            let end = finest.tag(named: name, frame: endFrame)
        else { return (.zero, .identity, false) }
        let backLerp = 1 - fraction
        func blend(_ first: Vector3, _ second: Vector3) -> Vector3 {
            let back = first * backLerp
            let front = second * fraction
            return back + front
        }
        var forward = blend(start.axis.forward, end.axis.forward)
        var left = blend(start.axis.left, end.axis.left)
        var up = blend(start.axis.up, end.axis.up)
        forward.normalize()
        left.normalize()
        up.normalize()
        return (blend(start.origin, end.origin), Axis(forward: forward, left: left, up: up), true)
    }
}
