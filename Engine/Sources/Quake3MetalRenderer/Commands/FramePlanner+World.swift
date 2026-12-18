// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3Game
import simd

/// Where a batch is drawn: its view, the space of its entity and what that entity gives its stages.
///
/// ``FramePlanner`` sets one whenever the draw list moves to another entity (`RB_RenderDrawSurfList`,
/// `tr_backend.c`), and every pass of the batch drawn after that carries it. 2D batches use
/// ``twoDimensional``.
///
/// ```swift
/// let scene = StageScene(time: time, identityLight: 1, viewOrigin: placement.viewOrigin,
///                        entity: placement.entity)
/// ```
struct BatchPlacement {
    /// The index in ``FramePlan/transforms`` of the matrix from the entity's space to clip space; `nil` in 2D.
    var transform: Int?

    /// The index in ``FramePlan/views`` of the view; `nil` in 2D.
    var view: Int?

    /// The viewer's origin in the entity's space (`backEnd.or.viewOrigin`).
    var viewOrigin: Vector3

    /// The viewer's origin in the world (`backEnd.viewParms.or.origin`).
    var worldViewOrigin: Vector3

    /// The viewer's axes (`backEnd.viewParms.or.axis`), for fog; the world's in 2D.
    var viewAxis = Axis.identity

    /// What the entity gives its stages: colour, scroll and light.
    var entity: StageEntity

    /// The part of the depth range the entity draws in: the near part for `RF_DEPTHHACK`.
    var depthRange = Calibration.DepthRange.full

    /// The view's far distance (`viewParms.zFar`), which sizes the sky box; 0 in 2D.
    var farDistance: Float = 0

    /// What the batch's deforms read: the view, the entity and their texts; 2D has the world's, unturned.
    var deform = DeformScene(time: 0, viewTime: 0)

    /// A Boolean value that indicates whether an entity draws the batch, rather than the world or 2D.
    var isEntity = false

    /// The matrix from the entity's space to the world's, which is the identity for the world itself.
    var worldFromEntity = matrix_identity_float4x4

    /// The index in ``FramePlan/modelShadows`` of the shadow the batch's entity casts, or `nil` when it casts none.
    var modelShadow: Int?

    /// The placement of 2D batches: the screen, and `backEnd.entity2D`, which id never fills.
    static let twoDimensional = BatchPlacement(
        transform: nil, view: nil, viewOrigin: .zero, worldViewOrigin: .zero,
        entity: StageEntity(colour: .zero, lightDirection: .zero))
}

extension FramePlanner {
    /// The entity number of the world in a sort key (`ENTITYNUM_WORLD`).
    static let worldEntity = SortKey.worldEntity

    /// Draws a 3D view's sorted surfaces in batches, as id's back end did (`RB_DrawSurfs` and
    /// `RB_RenderDrawSurfList`, `tr_backend.c`).
    ///
    /// A batch ends whenever the material, the fog, the light flag or (for a material that can't merge
    /// entities) the entity changes. Each surface adds its triangles the way `rb_surfaceTable` did; a batch about
    /// to pass id's 1,000 points or 6,000 indexes is drawn first (`RB_CHECKOVERFLOW`).
    ///
    /// - Parameter rendered: The view, whose ``RenderedView/draws`` name its surfaces in ``drawSurfaces``.
    /// - Throws: `EngineError.drop` for a stage id's back end stopped the game at, or a surface larger than a
    ///   batch.
    mutating func drawSurfaces(_ rendered: RenderedView) throws(EngineError) {
        // The view through a portal is drawn first, and the view over it.
        for portal in rendered.portalViews { try drawSurfaces(portal) }
        // Anything left from 2D is drawn first.
        try endBatch()
        batchMaterial = nil
        isTwoDimensional = false
        let parameters = rendered.parameters
        let viewIndex = frame.views.count
        let viewport = parameters.viewport
        frame.views.append(
            PlannedView(
                viewport: SIMD4(
                    Int(viewport.x), screenSize.y - Int(viewport.y + viewport.w), Int(viewport.z), Int(viewport.w)),
                clearsColour: worldSettings.usesFastSky && rendered.view.flags & ViewFrontEnd.noWorldModel == 0,
                firstDraw: frame.draws.count, isMirror: parameters.isMirror))
        let projection = Calibration.projectionMatrix(
            fieldOfViewX: parameters.fieldOfView.x, fieldOfViewY: parameters.fieldOfView.y,
            zNear: worldSettings.nearDistance, zFar: parameters.farDistance)
        let viewMatrix = Calibration.viewMatrix(origin: parameters.origin, axis: parameters.axis)
        if worldSettings.latchesView, frame.latch == nil, let latchBasis, !parameters.isPortal, !parameters.isMirror,
            rendered.view.flags & ViewFrontEnd.noWorldModel == 0
        {
            frame.latch = LatchedView(
                view: viewIndex, basis: latchBasis, projection: projection, origin: parameters.origin,
                axis: parameters.axis)
        }
        beginVolumetricFog(for: rendered, view: viewIndex)
        beginModelShadows(for: rendered, view: viewIndex)
        speeds.surfaces += rendered.draws.count
        let originalTime = Float(rendered.view.time) * 0.001
        time = originalTime
        var oldSort: UInt32?
        var oldMaterial = -1
        var oldFog = -1
        var oldLit = -1
        var oldEntity = -1
        for surface in drawSurfaces[rendered.draws] {
            let key = surface.key
            if key.packed != oldSort {
                oldSort = key.packed
                let material = registry[registry.sortedHandles[key.sortedIndex]]
                if key.sortedIndex != oldMaterial || key.fog != oldFog || key.dynamicLight != oldLit
                    || (key.entity != oldEntity && !material.isEntityMergeable)
                {
                    if oldMaterial >= 0 { try endBatch() }
                    begin(material.handle)
                    oldMaterial = key.sortedIndex
                    oldFog = key.fog
                    batchFog = key.fog
                    oldLit = key.dynamicLight
                }
                if key.entity != oldEntity {
                    place(
                        entity: key.entity, of: rendered, view: viewIndex, projection: projection,
                        viewMatrix: viewMatrix, originalTime: originalTime)
                    oldEntity = key.entity
                }
            }
            try add(surface, of: rendered)
        }
        try endBatch()
        time = originalTime
        batchMaterial = nil
        batchPlacement = nil
        batchFog = 0
        finishShadows(parameters, view: viewIndex, clipFromWorld: projection * viewMatrix)
        try renderFlares(parameters, view: viewIndex, time: rendered.view.time)
    }

    /// Moves the draw list to an entity: its time, its space and its lights.
    ///
    /// As in id, the open batch's time restarts from the entity's without the material's clamp.
    ///
    /// - Parameters:
    ///   - entity: The entity's number in the view, or ``worldEntity``.
    ///   - rendered: The view.
    ///   - view: The view's index in the plan.
    ///   - projection: The view's projection.
    ///   - viewMatrix: The matrix from the world to the viewer's space, flipped to Metal's axes.
    ///   - originalTime: The view's time in seconds.
    private mutating func place(
        entity: Int, of rendered: RenderedView, view: Int, projection: simd_float4x4, viewMatrix: simd_float4x4,
        originalTime: Float
    ) {
        let eye = rendered.parameters.origin
        let orientation: Orientation
        var stageEntity = StageEntity(colour: .zero, lightDirection: .zero)
        var depthRange = Calibration.DepthRange.full
        var drawn: RenderEntity?
        if entity != Self.worldEntity, rendered.entities.indices.contains(entity) {
            let model = rendered.entities[entity]
            drawn = model
            time = originalTime - model.shaderTime
            // R_RotateForEntity leaves everything but models in the world's space.
            orientation =
                model.type == ViewFrontEnd.modelKind
                ? Orientation(entity: model, viewOrigin: eye) : .world(viewOrigin: eye)
            // trRefEntity_t's light, which only lit entities set.
            let light = rendered.entityLights.indices.contains(entity) ? rendered.entityLights[entity] : nil
            stageEntity = StageEntity(
                colour: model.shaderColour, textureScroll: model.shaderTextureCoordinates,
                ambientLight: light?.ambient ?? .zero, directedLight: light?.directed ?? .zero,
                lightDirection: light?.direction ?? .zero)
            if model.effects & ViewFrontEnd.depthHackFlag != 0 { depthRange = .weapon }
        } else {
            time = originalTime
            orientation = .world(viewOrigin: eye)
        }
        if let handle = batchMaterial { batchTime = time - registry[handle].timeOffset }
        batchOrientation = orientation
        let axis = orientation.axis
        let model = simd_float4x4(
            columns: (
                SIMD4(axis.forward, 0), SIMD4(axis.left, 0), SIMD4(axis.up, 0), SIMD4(orientation.origin, 1)
            ))
        frame.transforms.append(projection * viewMatrix * model)
        if frame.latch?.view == view, depthRange != .weapon {
            frame.latch?.transforms.append(frame.transforms.count - 1)
        }
        frame.clipPlanes.append(Self.clipPlane(rendered.parameters.portalPlane, in: orientation))
        batchPlacement = BatchPlacement(
            transform: frame.transforms.count - 1, view: view, viewOrigin: orientation.viewOrigin,
            worldViewOrigin: eye, viewAxis: rendered.parameters.axis, entity: stageEntity, depthRange: depthRange,
            farDistance: rendered.parameters.farDistance,
            deform: Self.deformScene(
                rendered, orientation: orientation, entity: drawn, lightDirection: stageEntity.lightDirection),
            isEntity: drawn != nil, worldFromEntity: model)
        if view == frame.modelShadowView, drawn != nil {
            batchPlacement?.modelShadow = rendered.modelShadows.slot(of: entity)
        }
        // R_TransformDlights.
        viewLights = rendered.lights.map { light in
            var moved = light
            let offset = light.origin - orientation.origin
            moved.origin = Vector3(offset.dot(axis.forward), offset.dot(axis.left), offset.dot(axis.up))
            return moved
        }
    }

    /// Adds one draw surface's triangles to the batch (`rb_surfaceTable`, `tr_surface.c`).
    ///
    /// - Parameters:
    ///   - surface: The draw surface.
    ///   - rendered: The view it belongs to.
    /// - Throws: `EngineError.drop` when a surface alone is larger than a batch, or from drawing a full batch.
    private mutating func add(_ surface: DrawSurface, of rendered: RenderedView) throws(EngineError) {
        switch surface.source {
        case .world(let index):
            guard let world else { return }
            batchLights |= Int(surface.lightBits)
            switch world.surfaces[index].shape {
            case .face(let face):
                // RB_SurfaceFace gives every point the plane's normal.
                try add(face.vertices, indexes: face.indexes, normal: face.plane.normal)
            case .triangles(let triangles):
                try add(triangles.vertices, indexes: triangles.indexes, normal: nil)
            case .grid(let grid):
                let error = grid.lodError(
                    orientation: batchOrientation, viewOrigin: rendered.parameters.origin,
                    viewForward: rendered.parameters.axis.forward, curveError: worldSettings.lodCurveError)
                for chunk in grid.tessellated(lodError: error) {
                    try add(chunk.vertices, indexes: chunk.indexes, normal: nil)
                }
            case .flare(let flare):
                addFlare(flare, surface: index, in: rendered.parameters, time: rendered.view.time)
            case .skipped:
                break
            }
        case .polygon(let index):
            guard polygons.indices.contains(index) else { return }
            let corners = polygons[index].vertices
            guard corners.count >= 3 else { return }
            try makeRoom(vertices: corners.count, indexes: 3 * (corners.count - 2))
            let first = UInt32(batchVertices.count)
            for corner in corners {
                batchVertices.append(
                    SurfaceVertex(
                        position: corner.position, normal: .zero, texture: corner.textureCoordinates,
                        colour: corner.colour))
            }
            for fan in 0..<UInt32(corners.count - 2) {
                batchIndices += [first, first + fan + 1, first + fan + 2]
            }
        case .mesh(let model, let level, let surfaceIndex):
            guard let mesh = models.mesh(Int32(model)), rendered.entities.indices.contains(surface.key.entity) else {
                return
            }
            try addMesh(mesh.levels[level].surfaces[surfaceIndex], entity: rendered.entities[surface.key.entity])
        case .entity(let index):
            guard rendered.entities.indices.contains(index) else { return }
            try addEffect(rendered.entities[index], of: rendered)
        }
    }

    /// Adds points and triangles to the batch, drawing it first when they would pass its limits.
    ///
    /// - Parameters:
    ///   - vertices: The points.
    ///   - indexes: Three indexes into `vertices` for each triangle.
    ///   - normal: The normal every point gets, or `nil` to keep each point's own.
    /// - Throws: `EngineError.drop` when they are larger than a batch, or from drawing a full batch.
    private mutating func add(_ vertices: [DrawVertex], indexes: [Int32], normal: Vector3?) throws(EngineError) {
        try makeRoom(vertices: vertices.count, indexes: indexes.count)
        let first = Int32(batchVertices.count)
        for vertex in vertices {
            var converted = vertex.surfaceVertex
            if let normal { converted.normal = SIMD4(normal, 0) }
            batchVertices.append(converted)
        }
        for index in indexes { batchIndices.append(UInt32(first + index)) }
    }

    /// Draws the batch and starts another of the same material when `vertices` and `indexes` would pass its
    /// limits (`RB_CHECKOVERFLOW`, `tr_local.h`).
    ///
    /// - Parameters:
    ///   - vertices: The points about to be added.
    ///   - indexes: The indexes about to be added.
    /// - Throws: `EngineError.drop` when they alone pass the limits, as id's `RB_CheckOverflow` did.
    mutating func makeRoom(vertices: Int, indexes: Int) throws(EngineError) {
        guard
            batchVertices.count + vertices >= Self.batchVertexCapacity
                || batchIndices.count + indexes >= Self.batchIndexCapacity
        else { return }
        try endBatch()
        if vertices >= Self.batchVertexCapacity {
            throw .drop("RB_CheckOverflow: verts > MAX (\(vertices) > \(Self.batchVertexCapacity))")
        }
        if indexes >= Self.batchIndexCapacity {
            throw .drop("RB_CheckOverflow: indices > MAX (\(indexes) > \(Self.batchIndexCapacity))")
        }
        if let material = batchMaterial { begin(material) }
    }
}
