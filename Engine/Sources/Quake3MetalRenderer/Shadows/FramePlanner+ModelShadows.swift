// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import simd

/// One model shadow of a frame: the shadow, and the indexes of the world's casters inside its box.
///
/// The frame planner makes one for each of the view's ``ModelShadowList/shadows``; its index in
/// ``FramePlan/modelShadows`` is its slot in the maps: layer `2 * slot` holds its models, `2 * slot + 1` the world.
public struct ModelShadowFrame: Sendable {
    /// The shadow.
    public var shadow: ModelShadow

    /// The indexes in ``FramePlan/indices`` of the world's casters near the shadow's box, into
    /// ``ShadowCasters/points``.
    public var worldIndices: Range<Int>
}

/// One batch of a model drawn into a model shadow's map.
///
/// Its points are the batch's own in ``FramePlan/vertices``, after any deform has moved them, so the shadow moves
/// as the model does.
public struct ModelShadowCaster: Sendable {
    /// The batch's vertices, indexes and matrix to world space.
    public var caster: ShadowCaster

    /// The index in ``FramePlan/modelShadows`` of the shadow it is drawn into.
    public var slot: Int
}

extension FramePlanner {
    /// The most indexes of the world's casters a frame copies for its model shadows, an eighth of the frame's.
    static let modelShadowIndexBudget = FrameEncoder.indexCapacity / 8

    /// The key of the pass that darkens world surfaces in model shadows: the frame times the pass's colour, as
    /// id's shadows darkened (`GL_DST_COLOR`, `GL_ZERO`), reading the maps.
    static let modelShadowKey: PipelineKey = {
        var key = PipelineKey(sourceBlend: .destinationColour, destinationBlend: .zero)
        key.receivesModelShadows = true
        return key
    }()

    /// Plans the model shadows of the frame's first view of the world that isn't a portal's (doc D-22).
    ///
    /// Nothing happens when the world was loaded without ``modelShadowWorld``, when the frame already has its
    /// shadow view, or when the view has no shadows. Otherwise each shadow gets the indexes of the world's casters
    /// near its box copied into the frame, for its world layer, within ``modelShadowIndexBudget``; a shadow past the
    /// budget keeps an empty world layer, so it falls on whatever is under it.
    ///
    /// - Parameters:
    ///   - rendered: The view being planned.
    ///   - view: Its index in ``FramePlan/views``.
    mutating func beginModelShadows(for rendered: RenderedView, view: Int) {
        guard let world = modelShadowWorld, frame.modelShadowView == nil, !rendered.parameters.isPortal,
            !rendered.modelShadows.shadows.isEmpty
        else { return }
        frame.modelShadowView = view
        var copied = 0
        for shadow in rendered.modelShadows.shadows {
            let start = frame.indices.count
            for surface in world.surfaces where surface.isNear(shadow.boxCentre, radius: shadow.boxRadius) {
                frame.indices += world.indices[surface.indices]
            }
            if copied + frame.indices.count - start > Self.modelShadowIndexBudget {
                frame.indices.removeSubrange(start...)
            }
            copied += frame.indices.count - start
            frame.modelShadows.append(ModelShadowFrame(shadow: shadow, worldIndices: start..<frame.indices.count))
        }
    }

    /// Adds the batch just planned to its entity's model shadow, when it casts one.
    ///
    /// A batch casts when its entity has a shadow (``BatchPlacement/modelShadow``), it isn't drawn with the
    /// weapon's depth range, and its material is opaque and not a sky, as id's stencil shadows asked. Nothing is
    /// added once ``FramePlan/transforms`` is full.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: Where the batch is drawn.
    ///   - vertices: The batch's vertices in ``FramePlan/vertices``.
    ///   - indices: The batch's indexes in ``FramePlan/indices``.
    mutating func addModelShadowCaster(
        _ material: Material, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>
    ) {
        guard let slot = placement.modelShadow, placement.depthRange == .full, material.sky == nil,
            material.sort == MaterialSort.opaque, frame.transforms.count < FrameEncoder.transformCapacity
        else { return }
        frame.transforms.append(placement.worldFromEntity)
        frame.clipPlanes.append(SIMD4(0, 0, 0, 1))
        let caster = ShadowCaster(vertices: vertices, indices: indices, transform: frame.transforms.count - 1)
        frame.modelShadowCasters.append(ModelShadowCaster(caster: caster, slot: slot))
    }

    /// Adds the pass that darkens the batch just planned where the frame's model shadows fall on it.
    ///
    /// Only the world's own surfaces in the shadow view receive, and only those whose material writes depth, which
    /// id fogged with `FP_EQUAL`: the pass draws over the batch's vertices where its depth is, multiplying the frame
    /// by the shadows' darkness at each pixel. It comes after the batch's stages and lights and before its fog, so the
    /// fog covers the shadow as it covers the surface. A batch whose box no shadow reaches gets none.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: The batch's placement.
    ///   - vertices: The batch's vertices in the frame.
    ///   - indices: The batch's indexes in the frame.
    mutating func addModelShadowReceiver(
        _ material: Material, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>
    ) {
        guard !frame.modelShadows.isEmpty, let view = frame.modelShadowView, placement.view == view,
            !placement.isEntity, material.fogPass == .equal
        else { return }
        var bounds = Bounds.empty
        for vertex in batchVertices { bounds.insert(vertex.point) }
        guard frame.modelShadows.contains(where: { $0.shadow.mayReach(bounds) }) else { return }
        var pass = volumeFogPass(material, placement: placement, vertices: vertices, indices: indices)
        pass.key = Self.modelShadowKey
        pass.texture0 = registry.textures.builtIn.white
        frame.draws.append(pass)
    }
}
