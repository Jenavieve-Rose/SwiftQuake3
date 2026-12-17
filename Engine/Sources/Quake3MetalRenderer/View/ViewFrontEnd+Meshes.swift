// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3Foundation
import Quake3Game

extension ViewFrontEnd {
    /// The flag that keeps an entity out of the eye's own view (`RF_THIRD_PERSON`).
    static let thirdPersonFlag: Int32 = 2

    /// The flag that draws an entity in the near part of the depth range (`RF_DEPTHHACK`).
    static let depthHackFlag: Int32 = 8

    /// The flag that keeps an entity from casting a stencil shadow (`RF_NOSHADOW`).
    static let noShadowFlag: Int32 = 64

    /// The flag that lights an entity from its lighting origin (`RF_LIGHTING_ORIGIN`).
    static let lightingOriginFlag: Int32 = 128

    /// The flag that casts a planar shadow at the entity's shadow plane (`RF_SHADOW_PLANE`).
    static let shadowPlaneFlag: Int32 = 256

    /// The flag that wraps frame numbers past the model's last (`RF_WRAP_FRAMES`).
    static let wrapFramesFlag: Int32 = 512

    /// Adds a mesh model's surfaces, after choosing its level and culling it (`R_AddMD3Surfaces`, `tr_mesh.c`).
    ///
    /// The entity's frames are first wrapped or checked, and the checked frames written back to
    /// ``viewEntities``, which the back end reads. The level comes from the projected size of the finest
    /// level's frame. A model wholly outside the frustum adds nothing; otherwise it is lit, its fog found, and
    /// each surface added with its material: the entity's custom one, its skin's for the surface's name, or the
    /// model's own for the entity's skin number. Shadows from 11.6 are added with the surfaces.
    ///
    /// - Parameters:
    ///   - mesh: The model.
    ///   - modelHandle: The model's handle, which draw sources carry.
    ///   - number: The entity's index in ``viewEntities``.
    ///   - context: The world, materials and models of the view.
    mutating func addMesh(_ mesh: MeshModel, handle modelHandle: Int32, entity number: Int, context: EntityContext) {
        var entity = viewEntities[number]
        let isPersonal = entity.effects & Self.thirdPersonFlag != 0 && !parameters.isPortal
        let frameCount = Int32(mesh.finest.frames.count)
        if entity.effects & Self.wrapFramesFlag != 0 {
            entity.frame %= frameCount
            entity.oldFrame %= frameCount
        }
        if !(0..<frameCount).contains(entity.frame) || !(0..<frameCount).contains(entity.oldFrame) {
            notices.append(
                ConsoleNotice(
                    "R_AddMD3Surfaces: no such frame \(entity.oldFrame) to \(entity.frame) for '\(mesh.name)'\n",
                    isForDevelopers: true))
            entity.frame = 0
            entity.oldFrame = 0
        }
        viewEntities[number] = entity
        let level = levelOfDetail(mesh, entity: entity)
        let model = mesh.levels[level]
        if cull(model, entity: entity) == .outside { return }
        if !isPersonal || settings.shadows > 1 { light(entity: number, context: context) }
        let fog = fogNumber(model, entity: entity, context: context)
        if settings.shadows == 4 && !isPersonal && entity.effects & (Self.noShadowFlag | Self.depthHackFlag) == 0 {
            noteShadowCaster(model, entity: number)
        }
        for (index, surface) in model.surfaces.enumerated() {
            let handle = surfaceMaterial(
                surface, materials: mesh.materials[level][index], entity: entity, context: context)
            let material = context.materials[handle]
            let source = DrawSource.mesh(model: Int(modelHandle), level: level, surface: index)
            let castsShadow = entity.effects & (Self.noShadowFlag | Self.depthHackFlag) == 0
            // cg_shadows 5 is id's stencil shadow repaired (doc D-23): the same models cast.
            let volumes = settings.shadows == 2 || settings.shadows == 5
            if !isPersonal && volumes && fog == 0 && castsShadow && material.sort == MaterialSort.opaque {
                addDraw(source, material: context.materials[context.materials.shadowMaterial], fog: 0, dynamicLight: 0)
            }
            if settings.shadows == 3 && fog == 0 && entity.effects & Self.shadowPlaneFlag != 0
                && material.sort == MaterialSort.opaque
            {
                let planar = context.materials.projectionShadowMaterial
                addDraw(source, material: context.materials[planar], fog: 0, dynamicLight: 0)
            }
            if !isPersonal { addDraw(source, material: material, fog: fog, dynamicLight: 0) }
        }
    }

    /// Returns the material a model surface draws with for an entity.
    ///
    /// - Parameters:
    ///   - surface: The surface.
    ///   - materials: The surface's own materials (`shaderIndex`).
    ///   - entity: The entity.
    ///   - context: The view's registries.
    /// - Returns: The material's handle.
    private mutating func surfaceMaterial(
        _ surface: ModelSurface, materials: [MaterialHandle], entity: RenderEntity, context: EntityContext
    ) -> MaterialHandle {
        let registry = context.materials
        if entity.customShader != 0 { return material(entity.customShader, in: registry).handle }
        if let skin = context.models.skins.surfaces(of: entity.customSkin) {
            let skinName = context.models.skins.name(of: entity.customSkin)
            guard let found = skin.first(where: { $0.name == surface.name }) else {
                notices.append(
                    ConsoleNotice(
                        "WARNING: no shader for surface \(surface.name) in skin \(skinName)\n", isForDevelopers: true))
                return registry.defaultMaterial
            }
            if found.material == registry.defaultMaterial {
                notices.append(
                    ConsoleNotice(
                        "WARNING: no shader for surface \(surface.name) in skin \(skinName)\n", isForDevelopers: true))
            } else if registry[found.material].isDefault {
                notices.append(
                    ConsoleNotice(
                        "WARNING: shader \(registry[found.material].name) in skin \(skinName) not found\n",
                        isForDevelopers: true))
            }
            return found.material
        }
        guard !materials.isEmpty else { return registry.defaultMaterial }
        // C's remainder keeps the sign of the skin number; id read in front of the list for a negative one.
        let index = Int(entity.skinNumber) % materials.count
        return materials[index < 0 ? index + materials.count : index]
    }

    /// Returns the level of detail to draw a model at for an entity (`R_ComputeLOD`).
    ///
    /// A model of one level always draws it. Otherwise the finest level's frame gives a sphere, whose projected
    /// radius on the screen picks the level: `(1 − radius × r_lodscale) × levels`, truncated. `r_lodbias` is
    /// added after, and the result is clamped to the levels the model has.
    ///
    /// - Parameters:
    ///   - mesh: The model.
    ///   - entity: The entity, its frame checked.
    /// - Returns: The level, 0 being the finest.
    func levelOfDetail(_ mesh: MeshModel, entity: RenderEntity) -> Int {
        let count = mesh.levels.count
        var level = 0
        if count >= 2 {
            let frame = mesh.finest.frames[Int(entity.frame)]
            let radius = Self.radius(of: frame.bounds)
            var fraction: Float = 0
            let projected = projectedRadius(radius, at: entity.origin)
            if projected != 0 {
                let scale = min(settings.lodScale, 20)
                fraction = 1 - projected * scale
            }
            fraction *= Float(count)
            level = Int(CConversion.truncated(fraction))
            level = max(0, min(level, count - 1))
        }
        level += settings.lodBias
        return max(0, min(level, count - 1))
    }

    /// Returns the screen height a sphere covers, as a fraction of half the screen, at most 1; 0 when its centre is
    /// behind the eye (`ProjectRadius`).
    ///
    /// id multiplied a point by the whole projection matrix; every term but these two is zero, so the result is
    /// the same to the bit.
    ///
    /// - Parameters:
    ///   - radius: The sphere's radius.
    ///   - location: Its centre, in the world.
    /// - Returns: The fraction.
    func projectedRadius(_ radius: Float, at location: Vector3) -> Float {
        let forward = parameters.axis.forward
        let distance = forward.dot(location) - forward.dot(parameters.origin)
        if distance <= 0 { return 0 }
        // ymax = zNear * tan(fov_y * M_PI / 360.0f), in double, kept as a float.
        let halfHeight = Float(Double(settings.nearDistance) * tan(Double(parameters.fieldOfView.y) * Double.pi / 360))
        let height = halfHeight - -halfHeight
        let scale = 2 * settings.nearDistance / height
        let projected = abs(radius) * scale / distance
        return min(projected, 1)
    }

    /// Returns the length of the vector to the corner of a box farthest from the origin on each axis
    /// (`RadiusFromBounds`, `q_math.c`).
    ///
    /// - Parameter bounds: The box.
    /// - Returns: The radius.
    static func radius(of bounds: Bounds) -> Float {
        let low = bounds.minimum
        let high = bounds.maximum
        let corner = Vector3(
            max(abs(low.x), abs(high.x)), max(abs(low.y), abs(high.y)), max(abs(low.z), abs(high.z)))
        return corner.length
    }

    /// Returns whether a model's frames are outside, inside or across the frustum (`R_CullModel`).
    ///
    /// An entity with normalised axes first tests the spheres of its two frames, which settle it when they agree
    /// on outside or inside; otherwise the box holding both frames is tested. Each result is counted in
    /// ``FrontEndSpeeds/modelSphereCulls`` and ``FrontEndSpeeds/modelBoxCulls`` for `r_speeds 2`; two spheres that
    /// disagree are counted nowhere, as in id.
    ///
    /// - Parameters:
    ///   - model: The level being drawn.
    ///   - entity: The entity, its frames checked, with ``orientation`` already its own.
    /// - Returns: The result.
    mutating func cull(_ model: MD3Model, entity: RenderEntity) -> FrustumCull {
        let new = model.frames[Int(entity.frame)]
        let old = model.frames[Int(entity.oldFrame)]
        if entity.hasUnnormalisedAxes == 0 {
            let newCull = cull(point: orientation.worldPoint(new.centre), radius: new.radius)
            let oldCull =
                entity.frame == entity.oldFrame
                ? newCull : cull(point: orientation.worldPoint(old.centre), radius: old.radius)
            if newCull == oldCull {
                switch newCull {
                case .inside: speeds.modelSphereCulls.x += 1
                case .clipped: speeds.modelSphereCulls.y += 1
                case .outside: speeds.modelSphereCulls.z += 1
                }
                if newCull != .clipped { return newCull }
            }
        }
        let box = Bounds(
            minimum: pointwiseMin(old.bounds.minimum, new.bounds.minimum),
            maximum: pointwiseMax(old.bounds.maximum, new.bounds.maximum))
        let result = cull(localBox: box)
        switch result {
        case .inside: speeds.modelBoxCulls.x += 1
        case .clipped: speeds.modelBoxCulls.y += 1
        case .outside: speeds.modelBoxCulls.z += 1
        }
        return result
    }

    /// Returns the first fog volume a model's frame sphere overlaps, or 0 (`R_ComputeFogNum`).
    ///
    /// The sphere's centre is the entity's origin plus the frame's local origin, unrotated, as in id.
    ///
    /// - Parameters:
    ///   - model: The level being drawn.
    ///   - entity: The entity.
    ///   - context: The view's world, `nil` for a view without one.
    /// - Returns: The fog's index in ``RenderWorld/fogs``, or 0.
    func fogNumber(_ model: MD3Model, entity: RenderEntity, context: EntityContext) -> Int {
        guard let world = context.world, world.fogs.count > 1 else { return 0 }
        let frame = model.frames[Int(entity.frame)]
        let centre = entity.origin + frame.centre
        for index in 1..<world.fogs.count {
            let bounds = world.fogs[index].bounds
            if all(centre - frame.radius .< bounds.maximum) && all(centre + frame.radius .> bounds.minimum) {
                return index
            }
        }
        return 0
    }

    /// Works out an entity's light from the grid and the view's lights, once a view (`R_SetupEntityLighting`).
    ///
    /// - Parameters:
    ///   - number: The entity's index in ``viewEntities``.
    ///   - context: The view's world and materials.
    mutating func light(entity number: Int, context: EntityContext) {
        guard entityLights[number] == nil else { return }
        let entity = viewEntities[number]
        let origin = entity.effects & Self.lightingOriginFlag != 0 ? entity.lightingOrigin : entity.origin
        let (light, _) = EntityLighting.light(
            at: origin, axis: entity.axis, lights: lights, grid: context.world?.lightGrid,
            mappings: context.materials.textures.mappings,
            scales: SIMD2(settings.ambientScale, settings.directedScale))
        entityLights[number] = light
    }
}

/// What adding entities needs from the scene: the world, the materials and the models.
///
/// ```swift
/// let context = EntityContext(world: world, materials: materials, models: models)
/// ```
struct EntityContext {
    /// The world, or `nil` for a view drawn without it.
    let world: RenderWorld?

    /// The materials.
    let materials: MaterialRegistry

    /// The models and skins.
    let models: RenderModels
}
