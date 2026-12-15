// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3FileSystem
import Quake3Foundation

/// The collision map the cgame traces against, and the box it made last (the client's use of `cm_load.c`).
///
/// The cgame loads the map with `trap_CM_LoadMap` and names models by numbers: 0 for the world, 1 and up for the
/// map's inline models, and two numbers for the one box id keeps (`CM_TempBoxModel`), which every new box replaces.
///
/// ```swift
/// var world = ClientWorld()
/// try world.load("maps/q3dm17.bsp", from: files)
/// let model = try world.model(world.temporaryBox(bounds, isCapsule: false))
/// ```
struct ClientWorld: ~Copyable {
    /// The number of the temporary box (`BOX_MODEL_HANDLE`).
    static let boxHandle: Int32 = 255

    /// The number of the temporary capsule (`CAPSULE_MODEL_HANDLE`).
    static let capsuleHandle: Int32 = 254

    /// The map, once loaded.
    private(set) var map: CollisionMap?

    /// The path of the map, which a second load of the same map keeps.
    private(set) var path = ""

    /// The bounds of the last temporary box or capsule.
    private var boxBounds = Bounds(minimum: .zero, maximum: .zero)

    /// The scratch space of traces.
    var workspace = TraceWorkspace()

    /// Loads a map, unless it is the one loaded (`CM_LoadMap`).
    ///
    /// - Parameters:
    ///   - path: The map's path, such as `maps/q3dm17.bsp`.
    ///   - files: The game's files.
    /// - Throws: `EngineError.drop(_:)` when the file is missing or damaged.
    mutating func load(_ path: String, from files: GameFileSystem) throws(EngineError) {
        if map != nil, path.matchesIgnoringCase(self.path) { return }
        guard let contents = try? files.contents(of: path) else {
            throw .drop("Couldn't load \(path)")
        }
        let file: BSPFile
        do { file = try BSPFile(contents: contents, file: path) } catch { throw .drop("\(error)") }
        map = try CollisionMap(file)
        self.path = path
    }

    /// Forgets the map (`CM_ClearMap`).
    mutating func clear() {
        map = nil
        path = ""
    }

    /// Makes the temporary box or capsule (`CM_TempBoxModel`).
    ///
    /// - Parameters:
    ///   - bounds: The box.
    ///   - isCapsule: Whether it is a capsule.
    /// - Returns: The number that names it.
    mutating func temporaryBox(_ bounds: Bounds, isCapsule: Bool) -> Int32 {
        boxBounds = bounds
        return isCapsule ? Self.capsuleHandle : Self.boxHandle
    }

    /// Returns the model a number names (`CM_ClipHandleToModel`).
    ///
    /// - Parameter handle: The number.
    /// - Returns: The model.
    /// - Throws: `EngineError.drop(_:)` when no map is loaded or the number names no model.
    func model(_ handle: Int32) throws(EngineError) -> ClipModel {
        guard let map else { throw .drop("CM_ClipHandleToModel: bad handle \(handle)") }
        switch handle {
        case Self.boxHandle: return .box(boxBounds)
        case Self.capsuleHandle: return .capsule(boxBounds)
        case 0..<Int32(map.modelCount): return try map.model(at: Int(handle))
        default: throw .drop("CM_ClipHandleToModel: bad handle \(handle)")
        }
    }
}
