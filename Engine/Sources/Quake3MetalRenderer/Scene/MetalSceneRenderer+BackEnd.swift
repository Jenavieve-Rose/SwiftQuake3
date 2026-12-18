// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_init.c` (`R_SyncRenderThread`) and
// `tr_image.c` (`R_SetColorMappings`) and `tr_shader.c` (what registration hands the GPU).
import Quake3Foundation

extension MetalSceneRenderer {
    /// Sets the final pass's ramp from colour mappings (`R_SetColorMappings`, `GLimp_SetGamma`).
    ///
    /// Without a device ramp (`deviceSupportsGamma` off) the frame is shown as it is, as id left the display
    /// alone then.
    ///
    /// - Parameter mappings: The mappings, whose gamma table includes the overbright shift.
    func setDisplayRamp(_ mappings: ColorMappings) {
        syncBackEnd()
        renderer.displayRamp = textureSettings.deviceSupportsGamma ? mappings.gammaTable : Array(0...255)
        rampGamma = textureSettings.gamma
    }

    /// Waits for the frame the back end is drawing, if any, and keeps its failure for ``takeError()``
    /// (`R_SyncRenderThread`, `tr_init.c`).
    ///
    /// Everything that touches the renderer, the encoder, the texture cache or ``planner`` calls it first, so that
    /// only one thread uses them at a time. A frame the render thread planned gives back the planner here, with
    /// its notices and its `r_speeds` texture bytes.
    func syncBackEnd() {
        guard isBackEndBusy else { return }
        isBackEndBusy = false
        let error = backEnd.wait()
        if let planned = unsafe backEnd.takePlanned() {
            planner = unsafe planned.planner
            notices += unsafe planned.notices
            if let bytes = unsafe planned.imageBytes { lastImageBytes = bytes }
        }
        if let error, pendingError == nil { pendingError = error }
    }

    /// Sends what registrations made since the last call to the GPU: new textures, and pipelines for new keys.
    ///
    /// - Throws: `EngineError.fatal` when Metal can't make them.
    func sendToGPU() throws(EngineError) {
        syncBackEnd()
        guard var materials else { return }
        let uploads = materials.takePendingUploads()
        let keys = materials.takePendingPipelineKeys()
        notices += materials.textures.takeNotices() + materials.takeNotices()
        self.materials = materials
        planner?.registry = materials
        try cache.upload(uploads)
        try pipelines.prepare(keys)
    }
}
