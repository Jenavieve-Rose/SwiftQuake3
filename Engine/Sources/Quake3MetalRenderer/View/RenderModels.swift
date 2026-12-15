// SPDX-License-Identifier: GPL-2.0-or-later

/// What a model handle stands for (`modtype_t`, `tr_local.h`).
public enum RenderModelKind: Equatable, Sendable {
    /// Handle 0, and any model that failed to load: drawn as the default material (`MOD_BAD`).
    case bad

    /// One of the world's brush models, `*0` to `*N`, by its index in ``RenderWorld/submodels`` (`MOD_BRUSH`).
    case brush(Int)

    /// A mesh model by name, which Phase 11 loads; until then it draws nothing.
    case mesh(String)
}

/// The renderer's models by handle (`tr.models`, `tr_model.c`).
///
/// ``reset()`` gives handle 0 to a bad model, as `R_ModelInit` does; loading a world names its brush models
/// `*0`, `*1` and on, and the client registers the rest by name. A name registered twice gets its first handle.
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
    private var models: [(name: String, kind: RenderModelKind)] = [("", .bad)]

    /// Creates the list with only the bad model.
    public init() {}

    /// The number of handles given out, the bad model's included.
    public var count: Int { models.count }

    /// Accesses the model with handle `handle`; a handle out of range reads as the bad model, as
    /// `R_GetModelByHandle` does.
    public subscript(handle: Int32) -> RenderModelKind {
        models.indices.contains(Int(handle)) ? models[Int(handle)].kind : .bad
    }

    /// Forgets every model but the bad one (`R_ModelInit`).
    public mutating func reset() { models.removeSubrange(1...) }

    /// Names the world's brush models `*0` to `*N` (`R_LoadSubmodels`, `tr_bsp.c`).
    ///
    /// - Parameter count: The number of brush models in the world.
    public mutating func addBrushModels(count: Int) {
        for index in 0..<count where models.count < Self.maximumCount {
            models.append(("*\(index)", .brush(index)))
        }
    }

    /// Adds a model the renderer looked for, found or not, and returns its handle; 0 when it wasn't found.
    ///
    /// The Metal renderer keeps its handles in step with the model files it reads: every new name takes the next
    /// handle, as id's `R_RegisterModel` allocated one before loading, and a missing file's handle stays bad.
    ///
    /// ```swift
    /// let handle = models.register("models/powerups/armor/armor_red.md3", exists: true)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The model's path.
    ///   - exists: Whether its file was found.
    /// - Returns: The handle, or 0.
    public mutating func register(_ name: String, exists: Bool) -> Int32 {
        guard !name.isEmpty else { return 0 }
        if let index = models.firstIndex(where: { $0.name == name }) {
            return models[index].kind == .bad ? 0 : Int32(index)
        }
        guard models.count < Self.maximumCount else { return 0 }
        models.append((name, exists ? .mesh(name) : .bad))
        return exists ? Int32(models.count - 1) : 0
    }

    /// Returns the handle of a model, adding it if it is new (`RE_RegisterModel`).
    ///
    /// - Parameter name: The model's file name, or a brush model's `*N`.
    /// - Returns: The handle; 0 for an empty name or when the list is full.
    public mutating func register(_ name: String) -> Int32 {
        guard !name.isEmpty else { return 0 }
        if let index = models.firstIndex(where: { $0.name == name }) {
            return models[index].kind == .bad ? 0 : Int32(index)
        }
        guard models.count < Self.maximumCount else { return 0 }
        models.append((name, .mesh(name)))
        return Int32(models.count - 1)
    }
}
