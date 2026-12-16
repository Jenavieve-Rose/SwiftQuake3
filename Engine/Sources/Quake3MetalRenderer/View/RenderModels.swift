// SPDX-License-Identifier: GPL-2.0-or-later

/// What a model handle stands for (`modtype_t`, `tr_local.h`).
public enum RenderModelKind: Equatable, Sendable {
    /// Handle 0, and any model that failed to load: drawn as the default material (`MOD_BAD`).
    case bad

    /// One of the world's brush models, `*0` to `*N`, by its index in ``RenderWorld/submodels`` (`MOD_BRUSH`).
    case brush(Int)

    /// A mesh model, by its index in ``RenderModels/meshes`` (`MOD_MESH`).
    case mesh(Int)
}

/// The renderer's models by handle (`tr.models`, `tr_model.c`).
///
/// ``reset()`` gives handle 0 to a bad model, as `R_ModelInit` does; loading a world names its brush models
/// `*0`, `*1` and on, and ``register(_:loading:)`` reads mesh models by name (`RenderModels+Loading.swift`). A
/// name registered twice gets its first handle, and a name that failed keeps a bad handle so that it isn't read
/// again.
///
/// ```swift
/// var models = RenderModels()
/// models.addBrushModels(count: world.submodels.count)
/// let door = models.register("*1")  // 2
/// models[door]                       // .brush(1)
/// ```
public struct RenderModels: Sendable {
    /// The most models id holds (`MAX_MOD_KNOWN`).
    public static let maximumCount = 1024

    /// The models in handle order, with their names.
    var models: [(name: String, kind: RenderModelKind)] = [("", .bad)]

    /// The mesh models that ``RenderModelKind/mesh(_:)`` handles point at, in the order they loaded.
    public internal(set) var meshes: [MeshModel] = []

    /// The skins, which entities name by handle (`tr.skins`); kept here because the same views read both.
    public var skins = RenderSkins()

    /// Creates the list with only the bad model.
    public init() {}

    /// The number of handles given out, the bad model's included.
    public var count: Int { models.count }

    /// Accesses the model with handle `handle`; a handle out of range reads as the bad model, as
    /// `R_GetModelByHandle` does.
    public subscript(handle: Int32) -> RenderModelKind {
        models.indices.contains(Int(handle)) ? models[Int(handle)].kind : .bad
    }

    /// Returns the mesh model with handle `handle`, or `nil` when it is not a mesh.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The mesh, or `nil`.
    public func mesh(_ handle: Int32) -> MeshModel? {
        if case .mesh(let index) = self[handle] { return meshes[index] }
        return nil
    }

    /// Forgets every model but the bad one (`R_ModelInit`).
    public mutating func reset() {
        models.removeSubrange(1...)
        meshes.removeAll()
        skins = RenderSkins()
    }

    /// Names the world's brush models `*0` to `*N` (`R_LoadSubmodels`, `tr_bsp.c`).
    ///
    /// - Parameter count: The number of brush models in the world.
    public mutating func addBrushModels(count: Int) {
        for index in 0..<count where models.count < Self.maximumCount {
            models.append(("*\(index)", .brush(index)))
        }
    }

    /// Returns the handle of a model registered already: a brush model's `*N` or a mesh read before; 0 for
    /// any other name or one that failed.
    ///
    /// - Parameter name: The model's name, compared exactly.
    /// - Returns: The handle, or 0.
    public func register(_ name: String) -> Int32 {
        guard let index = models.firstIndex(where: { $0.name == name }), models[index].kind != .bad else {
            return 0
        }
        return Int32(index)
    }
}
