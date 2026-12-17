// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game

/// Where something lies against the view's frustum (`CULL_IN`, `CULL_CLIP`, `CULL_OUT`).
enum FrustumCull: Equatable {
    /// Wholly inside.
    case inside

    /// Partly inside, or too close to call.
    case clipped

    /// Wholly outside.
    case outside
}

extension ViewFrontEnd {
    /// The entity kinds id draws as one surface of their own (`RT_SPRITE` to `RT_RAIL_RINGS`).
    private static let wholeKinds: ClosedRange<Int32> = 2...6

    /// The model kind (`RT_MODEL`).
    static let modelKind: Int32 = 0

    /// The portal kind, which draws nothing (`RT_PORTALSURFACE`).
    static let portalKind: Int32 = 7

    /// The flag of entities drawn only in other views (`RF_THIRD_PERSON`).
    private static let thirdPerson: Int32 = 2

    /// The flag of entities drawn only in their own view (`RF_FIRST_PERSON`).
    private static let firstPerson: Int32 = 4

    /// Adds the scene's entities (`R_AddEntitySurfaces`, `tr_main.c`).
    ///
    /// The entities are copied into ``viewEntities`` first, because adding a mesh model checks its frames and
    /// writes them back, and ``entityLights`` is emptied for the lights worked out along the way.
    ///
    /// - Parameters:
    ///   - entities: The scene's entities.
    ///   - world: The world, or `nil` for a view without it.
    ///   - materials: The registry.
    ///   - models: The model handles.
    /// - Throws: `EngineError.drop` for an entity of a kind id cannot draw.
    mutating func addEntities(
        _ entities: ArraySlice<RenderEntity>, world: RenderWorld?, materials: MaterialRegistry, models: RenderModels
    ) throws(EngineError) {
        viewEntities = Array(entities)
        entityLights = Array(repeating: nil, count: entities.count)
        shadowCandidates.removeAll(keepingCapacity: true)
        let context = EntityContext(world: world, materials: materials, models: models)
        for (number, entity) in zip(0..., viewEntities) {
            currentEntity = number
            if entity.effects & Self.firstPerson != 0 && parameters.isPortal { continue }
            switch entity.type {
            case Self.portalKind:
                break
            case Self.wholeKinds:
                if entity.effects & Self.thirdPerson != 0 && !parameters.isPortal { continue }
                let material = material(entity.customShader, in: materials)
                addDraw(.entity(number), material: material, fog: spriteFog(entity, world: world), dynamicLight: 0)
            case Self.modelKind:
                orientation = entityOrientation(entity)
                switch models[entity.model] {
                case .bad:
                    if entity.effects & Self.thirdPerson != 0 && !parameters.isPortal { break }
                    _ = material(entity.customShader, in: materials)  // id looks it up, and may warn, then ignores it
                    addDraw(.entity(number), material: materials[materials.defaultMaterial], fog: 0, dynamicLight: 0)
                case .brush(let index):
                    if let world { addBrushModel(world.submodels[index], world: world, materials: materials) }
                case .mesh(let index):
                    addMesh(models.meshes[index], handle: entity.model, entity: number, context: context)
                }
            default:
                throw .drop("R_AddEntitySurfaces: Bad reType")
            }
        }
    }

    /// Returns the space of a model entity, with the viewer's origin in it (`R_RotateForEntity`).
    ///
    /// - Parameter entity: The entity.
    /// - Returns: Its orientation.
    private func entityOrientation(_ entity: RenderEntity) -> Orientation {
        Orientation(entity: entity, viewOrigin: parameters.origin)
    }

    /// Adds a brush model's surfaces, such as a door's (`R_AddBrushModelSurfaces`, `tr_world.c`).
    ///
    /// The lights are tested against the model's box in its own space (`R_DlightBmodel`). As in id, a surface
    /// that a light may reach is then tested against the first light alone, because the entity passes its
    /// yes-or-no where a surface expects a light's bits.
    ///
    /// - Parameters:
    ///   - model: The brush model.
    ///   - world: The world.
    ///   - materials: The registry.
    private mutating func addBrushModel(_ model: WorldSubmodel, world: RenderWorld, materials: MaterialRegistry) {
        if cull(localBox: model.bounds) == .outside { return }
        var needsLights = 0
        for light in lights {
            let local = orientation.localPoint(light.origin)
            if any(local - model.bounds.maximum .> light.radius) || any(model.bounds.minimum - local .> light.radius) {
                continue
            }
            needsLights = 1
            break
        }
        for surface in model.surfaces {
            addSurface(surface, lightBits: needsLights)
        }
        flushCandidates(world: world, materials: materials)
    }

    /// Returns the first fog volume a sprite's sphere touches, or 0 (`R_SpriteFogNum`).
    ///
    /// - Parameters:
    ///   - entity: The sprite, beam or rail.
    ///   - world: The world, or `nil` for a view without it.
    /// - Returns: The fog's index, 0 for none.
    private func spriteFog(_ entity: RenderEntity, world: RenderWorld?) -> Int {
        guard let world, world.fogs.count > 1 else { return 0 }
        for index in 1..<world.fogs.count {
            let bounds = world.fogs[index].bounds
            if all(entity.origin - entity.radius .< bounds.maximum)
                && all(entity.origin + entity.radius .> bounds.minimum)
            {
                return index
            }
        }
        return 0
    }

    /// Returns where a box in the current space lies against the frustum (`R_CullLocalBox`, `tr_main.c`).
    ///
    /// - Parameter box: The box, in the space of ``orientation``.
    /// - Returns: Inside, clipped or outside; always clipped when `r_nocull` is on.
    func cull(localBox box: Bounds) -> FrustumCull {
        if settings.ignoresCulling { return .clipped }
        var corners: [Vector3] = []
        corners.reserveCapacity(8)
        for corner in 0..<8 {
            let local = Vector3(
                corner & 1 != 0 ? box.maximum.x : box.minimum.x,
                corner & 2 != 0 ? box.maximum.y : box.minimum.y,
                corner & 4 != 0 ? box.maximum.z : box.minimum.z)
            let axis = orientation.axis
            corners.append(orientation.origin + axis.forward * local.x + axis.left * local.y + axis.up * local.z)
        }
        var anyBehind = false
        for plane in parameters.frustum {
            var front = false
            var behind = false
            for corner in corners {
                if corner.dot(plane.normal) > plane.distance {
                    front = true
                    if behind { break }
                } else {
                    behind = true
                }
            }
            if !front { return .outside }
            anyBehind = anyBehind || behind
        }
        return anyBehind ? .clipped : .inside
    }

    /// Returns where a sphere lies against the frustum (`R_CullPointAndRadius`, `tr_main.c`).
    ///
    /// - Parameters:
    ///   - point: The sphere's centre, in the world.
    ///   - radius: Its radius.
    /// - Returns: Inside, clipped or outside; always clipped when `r_nocull` is on.
    func cull(point: Vector3, radius: Float) -> FrustumCull {
        if settings.ignoresCulling { return .clipped }
        var mightBeClipped = false
        for plane in parameters.frustum {
            let distance = point.dot(plane.normal) - plane.distance
            if distance < -radius { return .outside }
            if distance <= radius { mightBeClipped = true }
        }
        return mightBeClipped ? .clipped : .inside
    }
}

extension Orientation {
    /// Creates the space of a model entity, with the viewer's origin in it (`R_RotateForEntity`, `tr_main.c`).
    ///
    /// An entity whose axes are not unit length (`nonNormalizedAxes`) is scaled by the length of its forward axis
    /// when the viewer is brought into its space.
    ///
    /// ```swift
    /// let door = Orientation(entity: entity, viewOrigin: view.parameters.origin)
    /// ```
    ///
    /// - Parameters:
    ///   - entity: The entity.
    ///   - eye: The viewer's origin in the world.
    init(entity: RenderEntity, viewOrigin eye: Vector3) {
        let offset = eye - entity.origin
        var scale: Float = 1
        if entity.hasUnnormalisedAxes != 0 {
            let length = entity.axis.forward.length
            scale = length == 0 ? 0 : 1 / length
        }
        let local = Vector3(
            offset.dot(entity.axis.forward) * scale, offset.dot(entity.axis.left) * scale,
            offset.dot(entity.axis.up) * scale)
        self.init(origin: entity.origin, axis: entity.axis, viewOrigin: local)
    }
}
