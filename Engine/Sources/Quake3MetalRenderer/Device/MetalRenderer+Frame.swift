// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
public import Quake3Foundation

extension MetalRenderer {
    /// Draws one frame and hands it to the surface.
    ///
    /// The frame takes the next ``FrameSlot``, records its passes into the slot's command buffer, and only
    /// then asks the surface for a target, so that a window's drawable is held as briefly as possible. It is
    /// committed with the drawable's wait and present, and the queue then signals the frame's number on
    /// ``frameEvent``. The CPU never waits for the GPU here unless the slot's previous frame is unfinished.
    ///
    /// Until the scene and 2D passes arrive (chunks 9.6 and Phase 10) the frame is only cleared, as 1.32b
    /// does each frame with `r_clear` or a black screen (`RB_BeginDrawingView`, `tr_backend.c`).
    ///
    /// ```swift
    /// try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
    /// ```
    ///
    /// - Parameter colour: The colour the frame starts as: red, green, blue and alpha, each 0 to 1.
    /// - Throws: `EngineError.fatal` when the GPU reported an error for an earlier frame, stopped, or an
    ///   encoder can't be made.
    public func drawFrame(clearingTo colour: SIMD4<Float>) throws(EngineError) {
        try faults.check()
        let slotIndex = Int((frameNumber + 1) % UInt64(Self.framesInFlight))
        try waitForSlot(slotIndex)
        frameNumber += 1
        slots[slotIndex].begin(frame: frameNumber)
        let commandBuffer = slots[slotIndex].commandBuffer
        let target: PresentationTarget?
        do {
            try encodeClear(into: commandBuffer, colour: colour)
            target = surface.nextTarget()
            if let target {
                try screenPass.encode(
                    into: commandBuffer, frame: targets.frame, target: target.texture,
                    uniforms: try slots[slotIndex].push(ScreenUniforms(ramp: displayRamp)))
            }
        } catch {
            // Leave the queue able to finish: close the buffer unsubmitted and still signal the frame.
            commandBuffer.endCommandBuffer()
            queue.signalEvent(frameEvent, value: frameNumber)
            throw error
        }
        commandBuffer.endCommandBuffer()
        submit([commandBuffer], drawable: target?.drawable)
        statistics.framesDrawn += 1
        if target == nil { statistics.framesNotShown += 1 }
    }

    /// Waits, if it must, until the GPU has finished the frame `slotIndex` last held.
    ///
    /// - Parameter slotIndex: The slot about to be reused.
    /// - Throws: `EngineError.fatal` when the GPU doesn't finish in time.
    func waitForSlot(_ slotIndex: Int) throws(EngineError) {
        let completion = slots[slotIndex].completionValue
        guard frameEvent.signaledValue < completion else { return }
        statistics.slotWaits += 1
        guard frameEvent.wait(untilSignaledValue: completion, timeoutMS: Self.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish frame \(completion)")
        }
    }

    /// Records the pass that clears the frame texture that holds the latest picture to `colour`.
    ///
    /// It starts with a barrier, because the previous frame's screen pass may still be reading the texture. With
    /// multisampling the next pass starts its samples from the cleared texture (``FrameSeed``).
    ///
    /// - Parameters:
    ///   - commandBuffer: The frame's command buffer, begun.
    ///   - colour: The clear colour, red, green, blue and alpha.
    /// - Throws: `EngineError.fatal` when the encoder can't be made.
    func encodeClear(into commandBuffer: any MTL4CommandBuffer, colour: SIMD4<Float>) throws(EngineError) {
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.frame
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(colour.x), green: Double(colour.y), blue: Double(colour.z), alpha: Double(colour.w))
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw EngineError.fatal("Couldn't begin the frame's first pass")
        }
        encoder.label = "Clear"
        encoder.barrier(afterQueueStages: .fragment, beforeStages: .fragment)
        encoder.endEncoding()
    }

    /// Commits a frame's command buffers together, presents `drawable` if there is one, and signals the frame's
    /// completion.
    ///
    /// The order is Metal 4's: wait for the drawable on the queue, commit, signal the drawable, present. The
    /// buffers run in the order given; a render pass split over several of them is stitched back into one.
    ///
    /// - Parameters:
    ///   - commandBuffers: The frame's own command buffer, then any encoding lanes' buffers, all ended.
    ///   - drawable: The drawable the screen pass drew into, or `nil` for an offscreen frame or none.
    func submit(_ commandBuffers: [any MTL4CommandBuffer], drawable: (any MTLDrawable)?) {
        if let drawable {
            present(commandBuffers, drawable: drawable)
        } else {
            commit(commandBuffers)
        }
        queue.signalEvent(frameEvent, value: frameNumber)
    }

    /// Commits command buffers of the current frame together, recording any fault the GPU reports for them.
    ///
    /// The buffers run in the order given; a render pass split over several of them is stitched back into one.
    /// The frame's completion isn't signalled: the caller signals ``frameEvent`` once the frame's last buffer is
    /// committed.
    ///
    /// - Parameter commandBuffers: The buffers, all ended.
    func commit(_ commandBuffers: [any MTL4CommandBuffer]) {
        queue.commit(commandBuffers, options: faultReportingOptions())
    }

    /// Commits command buffers that draw into `drawable`, then presents it.
    ///
    /// The order is Metal 4's: wait for the drawable on the queue, commit, signal the drawable, present. The
    /// frame's completion isn't signalled here.
    ///
    /// - Parameters:
    ///   - commandBuffers: The buffers, all ended; the last draws into the drawable.
    ///   - drawable: The window's drawable.
    func present(_ commandBuffers: [any MTL4CommandBuffer], drawable: any MTLDrawable) {
        queue.waitForDrawable(drawable)
        queue.commit(commandBuffers, options: faultReportingOptions())
        queue.signalDrawable(drawable)
        drawable.present()
    }

    /// Returns commit options whose feedback handler records a GPU error against the current frame's number.
    ///
    /// - Returns: The options.
    private func faultReportingOptions() -> MTL4CommitOptions {
        let options = MTL4CommitOptions()
        let faults = faults
        let frame = frameNumber
        options.addFeedbackHandler { feedback in
            if let error = feedback.error {
                faults.record("Frame \(frame): \(error.localizedDescription)")
            }
        }
        return options
    }
}
