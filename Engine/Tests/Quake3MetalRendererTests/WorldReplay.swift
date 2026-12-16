// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// Replays a trace of `Reference/id/assets_world.c` and `assets_view.c` through the port's world loader and front
/// end, and makes the rows id's capture wrote for each step.
///
/// Material steps go to ``MaterialReplay``; this adds loading a world, tessellating its patches, filling scenes,
/// rendering views and sampling the light grid.
///
/// ```swift
/// var replay = try WorldReplay(try ReferenceTrace(named: "assets-world.txt"))
/// for step in trace.steps { #expect(try replay.run(step) == WorldReplay.comparable(step)) }
/// ```
struct WorldReplay {
    /// The material replay, which owns the files and the registry.
    var materials: MaterialReplay

    /// The cvars of the world and the front end.
    var settings = WorldSettings()

    /// The loaded world, if any.
    var world: RenderWorld?

    /// The model handles.
    var models = RenderModels()

    /// The front end, which lives as long as id's `tr`.
    var frontEnd = ViewFrontEnd(settings: WorldSettings())

    /// The frame's scenes.
    var scene = SceneLists()

    /// The last view rendered, whose lights and flags `entitylight` uses as id's `tr.refdef` does.
    var lastView: RenderedView?

    /// Creates a replay with the trace's files.
    ///
    /// - Parameters:
    ///   - trace: The trace.
    ///   - isParallel: `com_parallel`: whether the front end splits its work over the machine's cores.
    /// - Throws: When the files cannot be written.
    init(_ trace: ReferenceTrace, isParallel: Bool = true) throws {
        materials = try MaterialReplay(trace)
        settings.isParallel = isParallel
        frontEnd.settings = settings
    }

    /// Creates a replay over mounted game data.
    ///
    /// - Parameters:
    ///   - assets: The game's files.
    ///   - isParallel: `com_parallel`: whether the front end splits its work over the machine's cores.
    init(assets: GameAssets, isParallel: Bool = true) {
        materials = MaterialReplay(assets: assets)
        settings.isParallel = isParallel
        frontEnd.settings = settings
    }

    /// Returns the rows of a step that a replay compares.
    ///
    /// - Parameter step: The step.
    /// - Returns: Its rows, without those of mounting.
    static func comparable(_ step: ReferenceTrace.Step) -> [[String]] { MaterialReplay.comparable(step) }

    /// Runs one step and returns the rows it makes.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, as id's capture writes them.
    /// - Throws: When the step cannot run at all.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "force":
            force(step.field(0), step.field(1))
            return try materials.run(step)
        case "worldinit":
            models.reset()
            scene.beginFrame()
            frontEnd.beginFrame()
            return []
        case "loadworld": return try loadWorld(step.field(0))
        case "tessellate": return tessellate(step)
        case "newframe", "clearscene", "addentity", "sprites", "light", "lights", "poly", "renderview",
            "lightpoint", "entitylight":
            return try runView(step)
        case "markfragments": return markFragments(step)
        case "registermodel", "registerskin", "addmodel", "lerptag", "modelbounds", "meshpoints":
            return try runMesh(step)
        default: return try materials.run(step)
        }
    }

    /// Loads a world and returns its rows.
    ///
    /// - Parameter name: The map's path.
    /// - Returns: The printed lines, then the world's rows, or the error id drops with.
    /// - Throws: `EngineError` other than a drop, which loading the map or the world gave.
    private mutating func loadWorld(_ name: String) throws -> [[String]] {
        guard var registry = materials.registry else { return [] }
        defer { materials.registry = registry }
        do {
            let map = try materials.assets.map(at: name)
            let loaded = try RenderWorld(map: map, name: name, materials: &registry, settings: settings)
            world = loaded
            models.addBrushModels(count: loaded.submodels.count)
            frontEnd.load(loaded)
            let printed = MaterialReplay.printed(registry.takeNotices() + loaded.notices)
            let writesLightmaps = !settings.usesVertexLighting && settings.lightmapMode != 2
            return printed
                + WorldRows.rows(
                    of: loaded, shaderCount: map.materials.count, lightmapCount: map.lightmaps.count,
                    materials: registry,
                    writesLightmaps: writesLightmaps)
        } catch {
            guard case .drop(let message) = error else { throw error }
            return MaterialReplay.printed(registry.takeNotices()) + [["error", message]]
        }
    }

    /// Tessellates a patch for a viewer, as `RB_SurfaceGrid` does from an empty batch.
    ///
    /// - Parameter step: The step: the surface, the viewer's origin and its forward axis.
    /// - Returns: The chunks' rows.
    private func tessellate(_ step: ReferenceTrace.Step) -> [[String]] {
        guard let world, case .grid(let grid) = world.surfaces[step.number(0)].shape else {
            return [["error", "not a grid"]]
        }
        let origin = Self.vector(step, at: 1)
        let error = grid.lodError(
            orientation: .world(viewOrigin: origin), viewOrigin: origin, viewForward: Self.vector(step, at: 4),
            curveError: settings.lodCurveError)
        return grid.tessellated(lodError: error).flatMap(WorldRows.chunkRows)
    }

    /// Reads three numbers of a step as a vector, with `strtof` as the capture does.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - index: The first field.
    /// - Returns: The vector.
    static func vector(_ step: ReferenceTrace.Step, at index: Int) -> Vector3 {
        Vector3(float(step, index), float(step, index + 1), float(step, index + 2))
    }

    /// Reads one field of a step as a float.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - index: The field.
    /// - Returns: The number, or 0 when the field is not one.
    static func float(_ step: ReferenceTrace.Step, _ index: Int) -> Float { Float(step.field(index)) ?? 0 }

    /// Sets a cvar the world or front end reads.
    ///
    /// - Parameters:
    ///   - name: The cvar.
    ///   - value: Its new value.
    private mutating func force(_ name: String, _ value: String) {
        let number = Int(value) ?? 0
        switch name {
        case "r_vertexLight": settings.usesVertexLighting = number != 0
        case "r_subdivisions": settings.subdivisions = Float(value) ?? 4
        case "r_noportals": break
        case "r_lodbias": settings.lodBias = number
        case "cg_shadows": settings.shadows = number
        default: return
        }
        frontEnd.settings = settings
    }
}
