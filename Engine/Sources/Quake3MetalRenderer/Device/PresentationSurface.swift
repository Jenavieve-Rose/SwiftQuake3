// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
public import Quake3Foundation

/// A width and a height in pixels.
///
/// The renderer's targets and surfaces are measured in these. Neither value is ever below 1.
///
/// ```swift
/// let size = PixelSize(width: 640, height: 480)
/// ```
public struct PixelSize: Equatable, Hashable, Sendable {
    /// The width in pixels, at least 1.
    public let width: Int

    /// The height in pixels, at least 1.
    public let height: Int

    /// Creates a size, raising each value to at least 1.
    ///
    /// A window being minimised or laid out can report 0; a Metal texture can't be that small.
    ///
    /// - Parameters:
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    public init(width: Int, height: Int) {
        self.width = max(width, 1)
        self.height = max(height, 1)
    }
}

/// The texture one frame is drawn into, and the drawable to present it with when there is one.
///
/// A ``PresentationSurface`` hands one out each frame from ``PresentationSurface/nextTarget()``, as late
/// in the frame as the renderer can ask.
public struct PresentationTarget {
    /// The texture the screen pass writes, the size of the surface.
    public let texture: any MTLTexture

    /// The drawable to present when the frame's work is committed, or `nil` for an offscreen surface.
    public let drawable: (any MTLDrawable)?

    /// Creates a target.
    ///
    /// - Parameters:
    ///   - texture: The texture to draw into.
    ///   - drawable: The drawable that owns `texture`, or `nil` when nothing is presented.
    public init(texture: any MTLTexture, drawable: (any MTLDrawable)?) {
        self.texture = texture
        self.drawable = drawable
    }
}

/// A type that receives the renderer's finished frames.
///
/// ``LayerSurface`` shows them in a window through a `CAMetalLayer`; ``OffscreenSurface`` keeps the last one
/// in a texture, for tests and `q3tool`. Together they replace the window side of id's `GLimp_*` functions
/// (`macosx/macosx_glimp.m`, `win32/win_glimp.c`). ``MetalRenderer`` asks for a target only after the rest of the
/// frame is encoded, so that a drawable is held for as short a time as possible.
///
/// ```swift
/// let surface = try OffscreenSurface(device: device, size: PixelSize(width: 640, height: 480))
/// let renderer = try MetalRenderer(device: device, surface: surface)
/// ```
public protocol PresentationSurface: AnyObject {
    /// The pixel format of every target the surface hands out.
    var pixelFormat: MTLPixelFormat { get }

    /// The size of every target the surface hands out.
    var size: PixelSize { get }

    /// The residency set that holds the surface's textures; the renderer adds it to its command queue.
    var residencySet: any MTLResidencySet { get }

    /// Changes the size of the targets handed out from now on.
    ///
    /// - Parameter size: The new size.
    /// - Throws: `EngineError.fatal` when a texture of that size can't be made.
    func resize(to size: PixelSize) throws(EngineError)

    /// Returns the texture to draw this frame into, or `nil` when there is none to draw into now.
    ///
    /// A window that is hidden or still being set up has no drawable; the renderer then finishes the frame
    /// without showing it.
    ///
    /// - Returns: The frame's target, or `nil`.
    func nextTarget() -> PresentationTarget?
}
