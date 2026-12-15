// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Foundation
import Quake3TestSupport
import QuartzCore
import Testing

@testable import Quake3MetalRenderer

/// The renderer's device and frame loop (chunk 9.1), drawn into offscreen surfaces.
@Suite("Device and frame", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct MetalRendererTests {
    /// Makes a renderer that draws into a new offscreen surface.
    ///
    /// - Parameter size: The surface's size.
    /// - Returns: The renderer and its surface.
    /// - Throws: `EngineError` when the setup fails.
    private func makeRenderer(size: PixelSize) throws -> (MetalRenderer, OffscreenSurface) {
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: size)
        return (try MetalRenderer(device: device, surface: surface), surface)
    }

    @Test("The module's default library holds the screen pass's functions")
    func libraryHoldsShaders() throws {
        let (renderer, _) = try makeRenderer(size: PixelSize(width: 1, height: 1))
        let names = Set(renderer.library.functionNames)
        #expect(names.isSuperset(of: ["screenVertex", "screenFragment"]))
    }

    @Test("A frame clears the surface to its colour")
    func clearsToColour() throws {
        let (renderer, surface) = try makeRenderer(size: PixelSize(width: 4, height: 3))
        try renderer.drawFrame(clearingTo: SIMD4(1, 0, 0.5, 1))
        try renderer.waitUntilIdle()
        // Blue, green, red, alpha; 0.5 is stored as 128.
        #expect(surface.readPixels() == Array(repeating: [128, 0, 255, 255], count: 12).flatMap(\.self))
    }

    @Test("Frames take the slots in turn and the GPU finishes each one")
    func cyclesSlots() throws {
        let (renderer, surface) = try makeRenderer(size: PixelSize(width: 2, height: 2))
        for frame in 1...10 {
            try renderer.drawFrame(clearingTo: SIMD4(Float(frame) / 10, 0, 0, 1))
        }
        try renderer.waitUntilIdle()
        #expect(renderer.frameEvent.signaledValue == 10)
        #expect(renderer.slots.map(\.completionValue) == [9, 10, 8])
        #expect(renderer.statistics.framesDrawn == 10)
        #expect(renderer.statistics.framesNotShown == 0)
        #expect(surface.readPixels() == Array(repeating: [0, 0, 255, 255], count: 4).flatMap(\.self))
    }

    @Test("A resize gives the frame texture and the surface the new size")
    func resizes() throws {
        let (renderer, surface) = try makeRenderer(size: PixelSize(width: 2, height: 2))
        try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
        try renderer.resize(to: PixelSize(width: 7, height: 5))
        try renderer.drawFrame(clearingTo: SIMD4(0, 1, 0, 1))
        try renderer.waitUntilIdle()
        #expect(renderer.targets.size == PixelSize(width: 7, height: 5))
        #expect(renderer.targets.frame.width == 7 && renderer.targets.frame.height == 5)
        #expect(surface.size == PixelSize(width: 7, height: 5))
        #expect(surface.readPixels() == Array(repeating: [0, 255, 0, 255], count: 35).flatMap(\.self))
    }

    @Test("A layer's drawable is drawn into and presented")
    func presentsDrawable() throws {
        let device = try #require(GPUSupport.device)
        let surface = LayerSurface(layer: CAMetalLayer(), device: device, size: PixelSize(width: 8, height: 8))
        let renderer = try MetalRenderer(device: device, surface: surface)
        for _ in 1...4 {
            try renderer.drawFrame(clearingTo: SIMD4(0, 0, 1, 1))
        }
        try renderer.resize(to: PixelSize(width: 16, height: 4))
        try renderer.drawFrame(clearingTo: SIMD4(0, 0, 1, 1))
        try renderer.waitUntilIdle()
        #expect(renderer.statistics.framesDrawn == 5)
        #expect(renderer.statistics.framesNotShown == 0)
        #expect(surface.size == PixelSize(width: 16, height: 4))
    }

    @Test("A frame with no target is finished without being shown")
    func finishesWithoutTarget() throws {
        let device = try #require(GPUSupport.device)
        let surface = try HiddenSurface(device: device)
        let renderer = try MetalRenderer(device: device, surface: surface)
        try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
        try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
        try renderer.waitUntilIdle()
        #expect(renderer.statistics.framesDrawn == 2)
        #expect(renderer.statistics.framesNotShown == 2)
    }

    @Test("A GPU error recorded for a frame stops the next one")
    func reportsFaults() throws {
        let (renderer, _) = try makeRenderer(size: PixelSize(width: 1, height: 1))
        renderer.faults.record("Frame 1: test fault")
        #expect(throws: EngineError.fatal("The GPU reported an error: Frame 1: test fault")) {
            try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
        }
        try renderer.drawFrame(clearingTo: SIMD4(0, 0, 0, 1))
    }
}

/// A surface that never has a target, like a window that is hidden or not yet on screen.
///
/// ```swift
/// let renderer = try MetalRenderer(device: device, surface: try HiddenSurface(device: device))
/// ```
private final class HiddenSurface: PresentationSurface {
    /// The pixel format the screen pass's pipeline is made for.
    let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// The size the frame texture is made at.
    let size = PixelSize(width: 1, height: 1)

    /// An empty residency set.
    let residencySet: any MTLResidencySet

    /// Creates the surface.
    ///
    /// - Parameter device: The renderer's device.
    /// - Throws: An error from Metal when the residency set can't be made.
    init(device: any MTLDevice) throws {
        residencySet = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
    }

    /// Does nothing: the surface has no texture to resize.
    ///
    /// - Parameter size: Ignored.
    func resize(to size: PixelSize) {}

    /// Returns `nil`, as a hidden window does.
    ///
    /// - Returns: `nil`.
    func nextTarget() -> PresentationTarget? { nil }
}
