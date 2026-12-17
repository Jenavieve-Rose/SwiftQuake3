// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Metal
public import Quake3Foundation

/// The Metal 4 renderer: its device, command queue, frames in flight and the passes every frame runs.
///
/// The host makes one at start-up with a ``PresentationSurface`` (1.32b's `R_Init` and `GLimp_Init`,
/// `tr_init.c`). Everything a frame needs is made here, once: the command queue, the shader library, the
/// pipeline compiler, a ``FrameSlot`` for each frame in flight, the frame texture and the screen pass's
/// pipeline. Nothing is made during a frame (design doc 6.4).
///
/// Each frame takes the next slot. If the GPU has not finished the frame that slot last held, the CPU waits
/// for it; with three frames in flight that happens only when the GPU falls behind, and
/// ``statistics`` counts it. Metal 4 retains nothing a command buffer uses, so every texture and buffer the
/// renderer draws with stays in its residency set, and the renderer waits for the GPU before it releases
/// one.
///
/// ```swift
/// let device = try MetalRenderer.makeDevice()
/// let surface = try OffscreenSurface(device: device, size: PixelSize(width: 640, height: 480))
/// let renderer = try MetalRenderer(device: device, surface: surface)
/// try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
/// ```
public final class MetalRenderer {
    /// The number of frames the CPU may record before the GPU finishes the oldest one.
    public static let framesInFlight = 3

    /// The GPU the renderer draws on.
    public let device: any MTLDevice

    /// Where the renderer's finished frames go.
    public let surface: any PresentationSurface

    /// How many frames were drawn, and how often one had to wait.
    public internal(set) var statistics = FrameStatistics()

    /// The queue every frame's command buffer is committed to.
    let queue: any MTL4CommandQueue

    /// The module's default library: every function in the `Shaders` folder.
    let library: any MTLLibrary

    /// The compiler every pipeline is made with, at setup or when materials are registered.
    let compiler: any MTL4Compiler

    /// The residency set that holds the renderer's own textures and buffers.
    let residency: any MTLResidencySet

    /// The event the queue signals with each frame's number once the GPU has finished it.
    let frameEvent: any MTLSharedEvent

    /// One slot for each frame in flight, used in turn.
    var slots: [FrameSlot]

    /// The textures each frame is drawn into before the screen pass.
    var targets: RenderTargets

    /// The pass that shows each frame on the surface through the display's ramp.
    let screenPass: ScreenPass

    /// The display's ramp: the byte shown for each of the frame's levels, the same for red, green and blue.
    ///
    /// It replaces 1.32b's hardware gamma ramp (`GLimp_SetGamma`): the scene renderer sets it to the colour
    /// mappings' gamma table, which includes the overbright shift, and it starts as the identity.
    public var displayRamp: [UInt8] = Array(0...255)

    /// The errors the GPU reported for committed frames, collected on Metal's feedback queue.
    let faults = GPUFaultLog()

    /// The number of the last frame committed; 0 before the first.
    var frameNumber: UInt64 = 0

    /// A Boolean value that indicates whether the frame texture is new, so the next frame clears it first.
    var frameNeedsClear = true

    /// Returns the system's default GPU, if it supports Metal 4.
    ///
    /// - Returns: The device.
    /// - Throws: `EngineError.fatal` when there is no GPU or it doesn't support Metal 4.
    public static func makeDevice() throws(EngineError) -> any MTLDevice {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw EngineError.fatal("No Metal device")
        }
        guard device.supportsFamily(.metal4) else {
            throw EngineError.fatal("\(device.name) doesn't support Metal 4")
        }
        return device
    }

    /// Sets up the renderer to draw on `device` into `surface`.
    ///
    /// - Parameters:
    ///   - device: A device that supports Metal 4, from ``makeDevice()``.
    ///   - surface: Where finished frames go; the frame texture takes its size.
    /// - Throws: `EngineError.fatal` when any part of the setup fails.
    public init(device: any MTLDevice, surface: any PresentationSurface) throws(EngineError) {
        self.device = device
        self.surface = surface
        do {
            let queueDescriptor = MTL4CommandQueueDescriptor()
            queueDescriptor.label = "Renderer"
            queue = try device.makeMTL4CommandQueue(descriptor: queueDescriptor)
            library = try device.makeDefaultLibrary(bundle: .module)
            let compilerDescriptor = MTL4CompilerDescriptor()
            compilerDescriptor.label = "Renderer"
            compiler = try device.makeCompiler(descriptor: compilerDescriptor)
            let residencyDescriptor = MTLResidencySetDescriptor()
            residencyDescriptor.label = "Renderer"
            residency = try device.makeResidencySet(descriptor: residencyDescriptor)
        } catch {
            throw EngineError.fatal("Couldn't set up the Metal 4 renderer: \(error)")
        }
        guard let frameEvent = device.makeSharedEvent() else {
            throw EngineError.fatal("Couldn't make the renderer's frame event")
        }
        frameEvent.label = "Frame completion"
        self.frameEvent = frameEvent
        slots = try (0..<Self.framesInFlight).map { index throws(EngineError) in
            try FrameSlot(device: device, index: index)
        }
        targets = try RenderTargets(device: device, size: surface.size)
        screenPass = try ScreenPass(
            device: device, library: library, compiler: compiler, pixelFormat: surface.pixelFormat)
        screenPass.bind(frame: targets.frame)
        residency.addAllocations(targets.allocations + slots.map(\.uniforms))
        residency.commit()
        queue.addResidencySets([residency, surface.residencySet])
    }

    deinit {
        // Metal 4 keeps nothing alive for the GPU, so the GPU must be done before anything is released.
        _ = frameEvent.wait(untilSignaledValue: frameNumber, timeoutMS: Self.gpuTimeout)
        queue.removeResidencySets([residency, surface.residencySet])
    }

    /// The longest the CPU waits for the GPU before treating it as stopped, in milliseconds.
    static let gpuTimeout: UInt64 = 10_000

    /// Waits until the GPU has finished every frame committed so far.
    ///
    /// Normal frames never call it. It is for a resize, a shutdown, and reading a frame back.
    ///
    /// - Throws: `EngineError.fatal` when the GPU reported an error or didn't finish in time.
    public func waitUntilIdle() throws(EngineError) {
        guard frameEvent.wait(untilSignaledValue: frameNumber, timeoutMS: Self.gpuTimeout) else {
            throw EngineError.fatal("The GPU didn't finish frame \(frameNumber)")
        }
        try faults.check()
    }

    /// Resizes the surface and the frame texture.
    ///
    /// The window calls it when its size or backing scale changes (1.32b restarted the whole renderer for a
    /// new mode, `vid_restart`). It waits for the GPU, because the old texture may still be in use.
    ///
    /// - Parameter size: The new size, in pixels.
    /// - Throws: `EngineError.fatal` when the GPU fails or a texture can't be made.
    public func resize(to size: PixelSize) throws(EngineError) {
        guard size != targets.size else { return }
        try waitUntilIdle()
        try surface.resize(to: size)
        try replaceTargets(with: RenderTargets(device: device, size: size, sampleCount: targets.sampleCount))
    }

    /// Returns the most samples a pixel can have, up to `requested`, that the device draws with.
    ///
    /// ```swift
    /// renderer.supportedSampleCount(4)  // 4 on Apple silicon
    /// renderer.supportedSampleCount(0)  // 1: no multisampling
    /// ```
    ///
    /// - Parameter requested: The samples asked for (`r_ext_multisample`); 0 and 1 mean none.
    /// - Returns: 8, 4 or 2 when the device supports it and no more was asked for; otherwise, 1.
    public func supportedSampleCount(_ requested: Int) -> Int {
        for count in [8, 4, 2] where count <= requested && device.supportsTextureSampleCount(count) {
            return count
        }
        return 1
    }

    /// The samples each pixel of the frame has: 1 without multisampling.
    public var sampleCount: Int { targets.sampleCount }

    /// Changes the samples each pixel of the frame has, making the targets again when the count changes.
    ///
    /// The scene renderer calls it as a registration begins, before it compiles pipelines, which must be made for
    /// the same count. It waits for the GPU, because the old targets may still be in use.
    ///
    /// - Parameter requested: The samples asked for, which ``supportedSampleCount(_:)`` lowers to what the device
    ///   supports.
    /// - Throws: `EngineError.fatal` when the GPU fails or a texture can't be made.
    public func setSampleCount(_ requested: Int) throws(EngineError) {
        let count = supportedSampleCount(requested)
        guard count != targets.sampleCount else { return }
        try waitUntilIdle()
        try replaceTargets(with: RenderTargets(device: device, size: targets.size, sampleCount: count))
    }

    /// Puts new targets in place of the old, which the GPU has finished with, and clears the next frame.
    ///
    /// - Parameter replacement: The new targets.
    private func replaceTargets(with replacement: RenderTargets) {
        residency.removeAllocations(targets.allocations)
        residency.addAllocations(replacement.allocations)
        residency.commit()
        targets = replacement
        frameNeedsClear = true
        screenPass.bind(frame: targets.frame)
    }
}
