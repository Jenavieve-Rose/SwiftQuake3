// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

extension MetalRenderer {
    /// Returns what the GPU found for the last frame's flare tests, waiting for that frame to finish (doc D-17).
    ///
    /// The planner makes the tests only with `r_flares` on, so only then does the next frame wait for the GPU, as
    /// id's `glReadPixels` waited for the frame it read.
    ///
    /// ```swift
    /// planner.flareResults = try renderer.flareResults(count: planner.pendingFlareTests, encoder: encoder)
    /// ```
    ///
    /// - Parameters:
    ///   - count: The number of tests the last frame's plan made.
    ///   - encoder: The encoder that drew it, whose slot holds the answers.
    /// - Returns: One value per test, in order: `true` where the flare's pixel passed; empty when `count` is 0 or
    ///   no frame has been drawn.
    /// - Throws: `EngineError.fatal` when the GPU doesn't finish the frame, or reported a fault.
    public func flareResults(count: Int, encoder: FrameEncoder) throws(EngineError) -> [Bool] {
        guard count > 0, frameNumber > 0 else { return [] }
        guard frameEvent.wait(untilSignaledValue: frameNumber, timeoutMS: Self.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the frame whose flares were tested")
        }
        try faults.check()
        return encoder.buffers[Int(frameNumber % UInt64(Self.framesInFlight))].flareResults(count: count)
    }

    /// Draws a frame's plan and, when the plan ends with `RC_SWAP_BUFFERS`, shows it (`RB_ExecuteRenderCommands`,
    /// `tr_backend.c`).
    ///
    /// The frame texture keeps what the last frame drew, as id's back buffer did without `r_clear`; a new texture
    /// is cleared to black first. The 2D passes draw with id's `glOrtho(0, width, height, 0, 0, 1)`
    /// (`Calibration.screenMatrix`). Waits only when every frame slot is still on the GPU, or for the frame itself
    /// when it takes a screenshot.
    ///
    /// The frame's passes are committed before the window's drawable is asked for, and the screen pass that
    /// copies the picture into the drawable is committed on its own after them. The GPU draws the scene while the
    /// drawable comes back from the display, and the frame holds the drawable only for the screen pass.
    ///
    /// ```swift
    /// let plan = try planner.plan(list.takeCommands())
    /// try renderer.drawFrame(plan, encoder: frameEncoder, textures: cache, registry: registry.textures)
    /// ```
    ///
    /// - Parameters:
    ///   - plan: The frame's passes.
    ///   - encoder: The frame encoder.
    ///   - textures: The textures.
    ///   - registry: The textures' entries and filter mode.
    /// - Returns: The screenshot, when the plan takes one.
    /// - Throws: `EngineError.fatal` when the GPU failed, a slot didn't come free, or the plan can't be encoded.
    @discardableResult
    public func drawFrame(
        _ plan: FramePlan, encoder: FrameEncoder, textures: TextureCache, registry: TextureRegistry
    ) throws(EngineError) -> Screenshot? {
        try faults.check()
        for upload in plan.uploads {
            try textures.prepareScratch(
                upload.texture, width: upload.frame.columns, height: upload.frame.rows, frame: frameNumber)
        }
        let slotIndex = Int((frameNumber + 1) % UInt64(Self.framesInFlight))
        try waitForSlot(slotIndex)
        frameNumber += 1
        slots[slotIndex].begin(frame: frameNumber)
        let commandBuffer = slots[slotIndex].commandBuffer
        do {
            if frameNeedsClear {
                try encodeClear(into: commandBuffer, colour: [0, 0, 0, 1])
                frameNeedsClear = false
            }
            let size = targets.size
            let uniforms = try slots[slotIndex].push(
                MaterialUniforms(
                    clipFromWorld: Calibration.screenMatrix(width: Float(size.width), height: Float(size.height))))
            try encoder.encode(
                plan, slot: slotIndex, into: commandBuffer, uniforms: uniforms, textures: textures, registry: registry)
        } catch {
            encoder.abandonLanes(slot: slotIndex)
            commandBuffer.endCommandBuffer()
            queue.signalEvent(frameEvent, value: frameNumber)
            throw error
        }
        // The scene goes to the GPU before the drawable is asked for, so the GPU draws it while the drawable comes
        // back from the display, and the frame holds the drawable only for the screen pass.
        encoder.finish(main: commandBuffer, slot: slotIndex) { buffers in commit(buffers) }
        statistics.framesDrawn += 1
        if plan.isShown {
            do {
                try presentFrame(slot: slotIndex, encoder: encoder)
            } catch {
                queue.signalEvent(frameEvent, value: frameNumber)
                throw error
            }
        }
        queue.signalEvent(frameEvent, value: frameNumber)
        guard let request = plan.screenshot?.request else { return nil }
        // A screenshot is the one time a frame waits for the GPU, as id's qglReadPixels did.
        guard frameEvent.wait(untilSignaledValue: frameNumber, timeoutMS: Self.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish the screenshot's frame")
        }
        try faults.check()
        let size = targets.size
        let count = size.width * size.height * 4
        let pixels = unsafe [UInt8](UnsafeRawBufferPointer(start: targets.readback.contents(), count: count))
        return Screenshot(request: request, width: size.width, height: size.height, pixels: pixels)
    }

    /// Takes the window's drawable, draws the finished frame into it with the screen pass, and presents it.
    ///
    /// The frame's other work is already committed; the screen pass goes in the slot's presentation command
    /// buffer and starts with a queue barrier, so it waits for it on the GPU. An offscreen target has no drawable
    /// to present; without a target at all the frame counts as not shown.
    ///
    /// - Parameters:
    ///   - slot: The frame's slot.
    ///   - encoder: The frame encoder, which owns the presentation command buffers.
    /// - Throws: `EngineError.fatal` when the screen pass's uniforms or encoder can't be made.
    private func presentFrame(slot: Int, encoder: FrameEncoder) throws(EngineError) {
        guard let target = surface.nextTarget() else {
            statistics.framesNotShown += 1
            return
        }
        let uniforms = try slots[slot].push(ScreenUniforms(ramp: displayRamp))
        let screenPass = screenPass
        let frame = targets.frame
        let buffer = try encoder.recordPresentation(slot: slot) { buffer throws(EngineError) in
            try screenPass.encode(into: buffer, frame: frame, target: target.texture, uniforms: uniforms)
        }
        if let drawable = target.drawable {
            present([buffer], drawable: drawable)
        } else {
            commit([buffer])
        }
    }
}
