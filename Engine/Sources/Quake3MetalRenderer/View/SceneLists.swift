public import Quake3Commands
// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation
public import Quake3Game

/// A light the client adds to a scene for one frame, such as a rocket's glow (`dlight_t`, `tr_local.h`).
///
/// ```swift
/// let light = DynamicLight(origin: muzzle, radius: 200, colour: Vector3(1, 0.75, 0), isAdditive: true)
/// ```
public struct DynamicLight: Equatable, Sendable {
    /// The light's centre, in world units.
    public var origin: Vector3

    /// How far the light reaches, in world units: the intensity the client gave.
    public var radius: Float

    /// The light's colour, each component from 0 to 1.
    public var colour: Vector3

    /// A Boolean value that indicates whether the light adds to what it lights instead of modulating it.
    public var isAdditive: Bool

    /// Creates a light.
    ///
    /// - Parameters:
    ///   - origin: The centre.
    ///   - radius: The reach.
    ///   - colour: The colour.
    ///   - isAdditive: Whether the light adds.
    public init(origin: Vector3, radius: Float, colour: Vector3, isAdditive: Bool) {
        self.origin = origin
        self.radius = radius
        self.colour = colour
        self.isAdditive = isAdditive
    }
}

/// A polygon the client adds to a scene for one frame, such as a mark or a particle (`srfPoly_t`).
public struct ScenePolygon: Equatable, Sendable {
    /// The material's handle as the client gave it.
    public var material: Int32

    /// The corners, in order around the polygon.
    public var vertices: [PolygonVertex]

    /// The fog volume the polygon's box touches, 0 for none.
    public var fog: Int
}

/// The entities, lights and polygons of the frame's scenes.
///
/// They are the lists of id's `backEndData` and the counters of `tr_scene.c`.
///
/// The client fills a scene with `add…` calls and renders it; a frame may hold several scenes, each starting
/// where the last one ended, and ``beginFrame()`` empties all of them. The limits are id's: 1,022 entities
/// (`ENTITYNUM_WORLD`), 32 lights (`MAX_DLIGHTS`), 600 polygons and 3,000 polygon vertices (`r_maxpolys`,
/// `r_maxpolyverts`), past which more are dropped.
///
/// ```swift
/// var scene = SceneLists()
/// scene.beginFrame()
/// try scene.add(entity)
/// let entities = scene.sceneEntities
/// ```
public struct SceneLists: Sendable {
    /// The most entities a frame holds.
    public static let maximumEntities = 1022

    /// The most lights a frame holds.
    public static let maximumLights = 32

    /// The most polygons a frame holds.
    public static let maximumPolygons = 600

    /// The most polygon vertices a frame holds.
    public static let maximumPolygonVertices = 3000

    /// The number of kinds of entity (`RT_MAX_REF_ENTITY_TYPE`).
    static let entityKindCount: Int32 = 8

    /// Every entity added this frame.
    public private(set) var entities: [RenderEntity] = []

    /// Every light added this frame.
    public private(set) var lights: [DynamicLight] = []

    /// Every polygon added this frame.
    public private(set) var polygons: [ScenePolygon] = []

    /// The number of polygon vertices added this frame.
    public private(set) var polygonVertexCount = 0

    /// Where the current scene's entities, lights and polygons start in the frame's lists.
    public private(set) var sceneStart = SIMD3<Int>(repeating: 0)

    /// Creates empty lists, with room for a frame's worth of each.
    public init() {
        entities.reserveCapacity(Self.maximumEntities)
        lights.reserveCapacity(Self.maximumLights)
        polygons.reserveCapacity(Self.maximumPolygons)
    }

    /// The current scene's entities.
    public var sceneEntities: ArraySlice<RenderEntity> { entities[sceneStart.x...] }

    /// The current scene's lights.
    public var sceneLights: ArraySlice<DynamicLight> { lights[sceneStart.y...] }

    /// The current scene's polygons.
    public var scenePolygons: ArraySlice<ScenePolygon> { polygons[sceneStart.z...] }

    /// Empties every list for a new frame, keeping their storage (`R_ToggleSmpFrame`, `tr_cmds.c`).
    public mutating func beginFrame() {
        entities.removeAll(keepingCapacity: true)
        lights.removeAll(keepingCapacity: true)
        polygons.removeAll(keepingCapacity: true)
        polygonVertexCount = 0
        sceneStart = .zero
    }

    /// Starts a new scene after what is already in the frame (`RE_ClearScene`, `tr_scene.c`).
    public mutating func clearScene() {
        sceneStart = SIMD3(entities.count, lights.count, polygons.count)
    }

    /// Adds an entity, unless the frame is full (`RE_AddRefEntityToScene`).
    ///
    /// - Parameter entity: The entity.
    /// - Throws: `EngineError.drop` when its kind is not one id knows.
    public mutating func add(_ entity: RenderEntity) throws(EngineError) {
        guard entities.count < Self.maximumEntities else { return }
        guard (0..<Self.entityKindCount).contains(entity.type) else {
            throw .drop("RE_AddRefEntityToScene: bad reType \(entity.type)")
        }
        entities.append(entity)
    }

    /// Adds a light, unless the frame is full or the light is dark (`RE_AddDynamicLightToScene`).
    ///
    /// - Parameter light: The light; one whose radius is 0 or less is dropped.
    public mutating func add(_ light: DynamicLight) {
        guard lights.count < Self.maximumLights, light.radius > 0 else { return }
        lights.append(light)
    }

    /// Adds polygons that share a material and a vertex count, finding the fog each is in (`RE_AddPolyToScene`).
    ///
    /// - Parameters:
    ///   - material: The material's handle; 0 is refused with a warning, as id does.
    ///   - vertexCount: The corners of each polygon.
    ///   - vertices: The corners of every polygon, one polygon after another.
    ///   - fogs: The world's fog volumes, index 0 standing for none, or an empty list without a world.
    /// - Returns: The warnings to print.
    public mutating func addPolygons(
        material: Int32, vertexCount: Int, vertices: [PolygonVertex], fogs: [WorldFog]
    ) -> [ConsoleNotice] {
        guard material != 0 else { return [ConsoleNotice("WARNING: RE_AddPolyToScene: NULL poly shader\n")] }
        guard vertexCount > 0 else { return [] }
        for start in stride(from: 0, to: vertices.count - vertexCount + 1, by: vertexCount) {
            guard polygonVertexCount + vertexCount <= Self.maximumPolygonVertices,
                polygons.count < Self.maximumPolygons
            else {
                return [
                    ConsoleNotice(
                        "WARNING: RE_AddPolyToScene: r_max_polys or r_max_polyverts reached\n",
                        isForDevelopers: true)
                ]
            }
            let corners = Array(vertices[start..<start + vertexCount])
            polygons.append(ScenePolygon(material: material, vertices: corners, fog: Self.fog(of: corners, in: fogs)))
            polygonVertexCount += vertexCount
        }
        return []
    }

    /// Returns the first fog volume a polygon's box touches, or 0.
    ///
    /// - Parameters:
    ///   - corners: The polygon's corners.
    ///   - fogs: The world's fog volumes.
    /// - Returns: The fog's index, 0 for none.
    private static func fog(of corners: [PolygonVertex], in fogs: [WorldFog]) -> Int {
        guard fogs.count > 1, let first = corners.first else { return 0 }
        var bounds = Bounds(minimum: first.position, maximum: first.position)
        for corner in corners.dropFirst() {
            bounds.minimum = pointwiseMin(bounds.minimum, corner.position)
            bounds.maximum = pointwiseMax(bounds.maximum, corner.position)
        }
        for index in 1..<fogs.count {
            let fog = fogs[index].bounds
            if all(bounds.maximum .>= fog.minimum) && all(bounds.minimum .<= fog.maximum) { return index }
        }
        return 0
    }
}
