// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension MetalSceneRenderer {
    /// Sets up a newly loaded world's model shadows under `cg_shadows 4` (doc D-22) or `cg_shadows 5` (D-23).
    ///
    /// With `cg_shadows 4` the frame encoder gets ``ModelShadowMaps`` (kept from the last world when there are
    /// some) holding the world's casters, and the planner the same casters, whose indexes near each shadow it copies
    /// into the frame. With `cg_shadows 5` only the planner gets the casters, to end each repaired volume at the
    /// surface under its model. Otherwise both let go of them, whatever `cg_shadows` becomes before the next world:
    /// no shadow-mapped shadows are planned, and repaired volumes reach id's 512 units. ``loadWorld(_:)`` calls it after the world's materials have reached the GPU, while the
    /// back end is idle.
    ///
    /// ```swift
    /// try prepareVolumetricFog(of: loaded)
    /// try prepareModelShadows(of: loaded)
    /// ```
    ///
    /// - Parameter world: The world just loaded.
    /// - Throws: `EngineError.fatal` when Metal can't make the maps or the world's buffer.
    func prepareModelShadows(of world: RenderWorld) throws(EngineError) {
        guard worldSettings.shadows == 4 || worldSettings.shadows == 5, let materials else {
            planner?.modelShadowWorld = nil
            encoder.modelShadowMaps = nil
            return
        }
        let casters = ShadowCasters(world: world, registry: materials)
        planner?.modelShadowWorld = casters
        guard worldSettings.shadows == 4 else {
            encoder.modelShadowMaps = nil
            return
        }
        let maps: ModelShadowMaps
        if let existing = encoder.modelShadowMaps {
            maps = existing
        } else {
            maps = try ModelShadowMaps(renderer: renderer)
        }
        try maps.load(casters)
        encoder.modelShadowMaps = maps
    }
}
