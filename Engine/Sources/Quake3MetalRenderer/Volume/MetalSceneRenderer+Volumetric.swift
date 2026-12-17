// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension MetalSceneRenderer {
    /// Sets up a newly loaded world's volumetric fog under `r_fog 2`: the froxel grid, and the shadows when there is
    /// something to shadow (doc D-21).
    ///
    /// A world gets volumetric fog when it has fog volumes, or haze. Its fogs and light grid go to the
    /// ``FroxelVolume``. A world has a sun when one of its sky materials has `q3map_sun`
    /// (``SunSetup/sun(of:registry:)``); lights get maps when `r_fogShadowLights` is above 0; with either, the
    /// ``ShadowMaps`` are made (or kept from the last world when they fit) and the sun's static map is drawn. When
    /// fog isn't volumetric or the world has none, the frame encoder lets go of the grid and the maps and the planner
    /// plans neither. ``loadWorld(_:)`` calls it after the world's materials have reached the GPU, while the back
    /// end is idle.
    ///
    /// ```swift
    /// try sendToGPU()
    /// try prepareVolumetricFog(of: loaded)
    /// ```
    ///
    /// - Parameter world: The world just loaded.
    /// - Throws: `EngineError.fatal` when Metal can't make the grid or the maps, or the GPU doesn't finish the
    ///   static map.
    func prepareVolumetricFog(of world: RenderWorld) throws(EngineError) {
        planner?.volumetric = nil
        let worldFogs = world.fogs.dropFirst()
        let hasHaze = worldSettings.fogHaze > 0
        guard worldSettings.fog == .volumetric, !worldFogs.isEmpty || hasHaze, let materials else {
            encoder.fogVolume = nil
            encoder.fogShadows = nil
            return
        }
        let volume: FroxelVolume
        if let existing = encoder.fogVolume {
            volume = existing
        } else {
            volume = try FroxelVolume(renderer: renderer)
            encoder.fogVolume = volume
        }
        let sun = SunSetup.sun(of: world, registry: materials)
        let lightCount = worldSettings.fogShadowLights
        var shadowSetup: FogShadowSetup?
        if sun != nil || lightCount > 0 {
            let casters = ShadowCasters(world: world, registry: materials)
            let shadows: ShadowMaps
            if let existing = encoder.fogShadows, existing.fits(hasSun: sun != nil, lightCount: lightCount) {
                shadows = existing
            } else {
                encoder.fogShadows = nil
                shadows = try ShadowMaps(renderer: renderer, hasSun: sun != nil, lightCount: lightCount)
                encoder.fogShadows = shadows
            }
            // The casters' box is the tightest that holds every shadow; a world without one uses its own box.
            let bounds = casters.indices.isEmpty ? (world.submodels.first?.bounds ?? casters.bounds) : casters.bounds
            let setup = sun.map { SunSetup(light: $0.light, world: .world(direction: $0.direction, bounds: bounds)) }
            try shadows.load(casters, sun: setup?.world)
            shadowSetup = FogShadowSetup(sun: setup, lightCount: shadows.lightCount, casters: casters)
        } else {
            encoder.fogShadows = nil
        }
        var fogs = worldFogs.map { FroxelFog(FogVolume(fog: $0)) }
        if hasHaze { fogs.append(FroxelFog(Self.haze(opaqueAt: worldSettings.fogHaze))) }
        try volume.load(fogs: fogs, grid: world.lightGrid, sun: shadowSetup?.sun)
        planner?.volumetric = VolumetricSetup(
            fogBounds: worldFogs.map(\.bounds), hasHaze: hasHaze, shadows: shadowSetup)
    }

    /// Returns volumetric fog's haze: a white fog everywhere that doesn't glow, lit like the map's fogs.
    ///
    /// ```swift
    /// let haze = MetalSceneRenderer.haze(opaqueAt: 4096)
    /// ```
    ///
    /// - Parameter distance: The distance at which it is opaque (`r_fogHaze`), in world units.
    /// - Returns: The haze.
    static func haze(opaqueAt distance: Float) -> FogVolume {
        FogVolume(bounds: nil, colour: SIMD3(repeating: 1), distanceToOpaque: distance, glows: false)
    }
}
