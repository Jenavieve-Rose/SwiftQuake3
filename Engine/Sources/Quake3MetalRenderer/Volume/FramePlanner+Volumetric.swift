// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import simd

extension FramePlanner {
    /// The most indexes of the world's casters a frame copies for its lights, a quarter of the frame's indexes.
    static let lightIndexBudget = FrameEncoder.indexCapacity / 4

    /// Plans volumetric fog at the frame's first view of the world that isn't seen through a portal (doc D-21).
    ///
    /// Nothing happens without ``volumetric``, when the frame already has its fog view, or for a portal's view or a
    /// view without the world (a model in a menu). Otherwise the view becomes ``FramePlan/fogView`` and gets its
    /// ``FramePlan/volume``: the view and the lights that reach fog (``VolumetricSetup/reachesFog(_:radius:)``),
    /// at most ``FroxelLighting/lightCapacity``, those with maps first. With shadows, the sun's map of moving things
    /// is centred on the view's origin when the world has a sun, and the brightest lights get maps of their own: at
    /// most ``FogShadowSetup/lightCount``, brightest being the largest radius times the strongest colour component.
    ///
    /// - Parameters:
    ///   - rendered: The view being planned.
    ///   - view: Its index in ``FramePlan/views``.
    mutating func beginVolumetricFog(for rendered: RenderedView, view: Int) {
        guard let setup = volumetric, frame.fogView == nil, !rendered.parameters.isPortal,
            rendered.view.flags & ViewFrontEnd.noWorldModel == 0
        else { return }
        frame.fogView = view
        let lights = rendered.lights.filter { $0.radius > 0 && setup.reachesFog($0.origin, radius: $0.radius) }
            .sorted { $0.radius * $0.colour.max() > $1.radius * $1.colour.max() }
        if let shadows = setup.shadows { planSun(shadows, origin: rendered.parameters.origin) }
        var mapped: [FroxelLight] = []
        var unmapped: [FroxelLight] = []
        for light in lights {
            var slot: Int?
            if let shadows = setup.shadows, frame.lightShadows.count < shadows.lightCount {
                slot = planLightShadow(light, casters: shadows.casters)
            }
            let entry = FroxelLight(origin: light.origin, radius: light.radius, colour: light.colour, shadowSlot: slot)
            if slot == nil { unmapped.append(entry) } else { mapped.append(entry) }
        }
        frame.volume = FroxelFrame(
            view: FroxelView(rendered.parameters),
            lights: Array((mapped + unmapped).prefix(FroxelLighting.lightCapacity)))
    }

    /// Plans the sun's map of moving things around the viewer, or the identity in its place without a sun.
    ///
    /// The first of ``FramePlan/shadowViews`` is always the sun's, so that each light's six faces follow it.
    ///
    /// - Parameters:
    ///   - shadows: The world's shadows.
    ///   - origin: The viewer's origin.
    private mutating func planSun(_ shadows: FogShadowSetup, origin: Vector3) {
        guard let sun = shadows.sun else {
            frame.shadowViews.append(matrix_identity_float4x4)
            return
        }
        let projection = SunProjection.around(
            origin, direction: sun.world.direction, extent: SunSetup.movingExtent,
            resolution: SunSetup.movingResolution, depthFrom: sun.world)
        frame.sun = SunFrame(projection: projection)
        frame.shadowViews.append(projection.clipFromWorld)
    }

    /// Plans a light's six-sided shadow map, copying the indexes of the world's casters within its radius into the
    /// frame.
    ///
    /// The copies for all the frame's lights stay within ``lightIndexBudget``; a light that would pass it gets no
    /// map.
    ///
    /// - Parameters:
    ///   - light: The light.
    ///   - casters: The world's casters.
    /// - Returns: The light's slot in the maps, or `nil` when it gets none.
    private mutating func planLightShadow(_ light: DynamicLight, casters: ShadowCasters) -> Int? {
        let copied = frame.lightShadows.reduce(0) { $0 + $1.worldIndices.count }
        let start = frame.indices.count
        for surface in casters.surfaces where surface.isNear(light.origin, radius: light.radius) {
            frame.indices += casters.indices[surface.indices]
        }
        guard copied + frame.indices.count - start <= Self.lightIndexBudget else {
            frame.indices.removeSubrange(start...)
            return nil
        }
        let projection = LightProjection(origin: light.origin, radius: light.radius)
        let slot = frame.lightShadows.count
        frame.lightShadows.append(
            LightShadow(
                projection: projection, colour: light.colour, slot: slot, worldIndices: start..<frame.indices.count))
        frame.shadowViews += projection.faces
        return slot
    }

    /// Adds the batch just planned to the frame's shadow maps, when it casts.
    ///
    /// A batch casts when it belongs to the view volumetric fog is planned for, the world has shadows, it is drawn
    /// by an entity rather than the world, isn't the first-person weapon (drawn with its own depth range), and its
    /// material casts (``ShadowCasters/castsShadow(_:)``). Nothing is added once ``FramePlan/transforms`` is full.
    ///
    /// - Parameters:
    ///   - material: The batch's material.
    ///   - placement: Where the batch is drawn.
    ///   - vertices: The batch's vertices in ``FramePlan/vertices``.
    ///   - indices: The batch's indexes in ``FramePlan/indices``.
    mutating func addShadowCaster(
        _ material: Material, placement: BatchPlacement, vertices: Range<Int>, indices: Range<Int>
    ) {
        guard volumetric?.shadows != nil, let view = frame.fogView, placement.view == view, placement.isEntity,
            placement.depthRange == .full, frame.transforms.count < FrameEncoder.transformCapacity,
            ShadowCasters.castsShadow(material)
        else { return }
        frame.transforms.append(placement.worldFromEntity)
        frame.clipPlanes.append(SIMD4(0, 0, 0, 1))
        frame.shadowCasters.append(
            ShadowCaster(vertices: vertices, indices: indices, transform: frame.transforms.count - 1))
    }
}
