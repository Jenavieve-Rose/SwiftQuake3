// SPDX-License-Identifier: GPL-2.0-or-later
public import Metal
public import QuartzCore

/// A surface that shows the renderer's frames in a window, through the window's `CAMetalLayer`.
///
/// The app's game view makes one from its layer at start-up. The layer owns the drawables and their
/// residency set; the surface sets the layer's device, pixel format and drawable size, and takes a drawable
/// each frame only when ``MetalRenderer`` asks for one, after the rest of the frame is encoded.
///
/// ```swift
/// let surface = LayerSurface(layer: metalLayer, device: device, size: PixelSize(width: 1920, height: 1080))
/// let renderer = try MetalRenderer(device: device, surface: surface)
/// ```
public final class LayerSurface: PresentationSurface {
    /// The pixel format of the layer's drawables: 8-bit blue, green, red and alpha.
    public let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// The size of the layer's drawables, in pixels.
    public private(set) var size: PixelSize

    /// The layer the frames are shown in.
    private let layer: CAMetalLayer

    /// Sets up `layer` to show frames drawn on `device`.
    ///
    /// The layer's drawables are written only by the screen pass's render target, so they are made
    /// frame-buffer only.
    ///
    /// - Parameters:
    ///   - layer: The window's layer.
    ///   - device: The device the renderer runs on.
    ///   - size: The size of the drawables, in pixels: the view's size times its backing scale.
    public init(layer: CAMetalLayer, device: any MTLDevice, size: PixelSize) {
        self.layer = layer
        self.size = size
        layer.device = device
        layer.pixelFormat = pixelFormat
        layer.framebufferOnly = true
        layer.drawableSize = CGSize(width: size.width, height: size.height)
    }

    /// The layer's residency set, which holds its drawables' textures.
    public var residencySet: any MTLResidencySet {
        layer.residencySet
    }

    /// Changes the size of the layer's drawables.
    ///
    /// - Parameter size: The new size, in pixels.
    public func resize(to size: PixelSize) {
        layer.drawableSize = CGSize(width: size.width, height: size.height)
        self.size = size
    }

    /// Takes the layer's next drawable, or returns `nil` when the layer has none to give.
    ///
    /// - Returns: The drawable's texture and the drawable, or `nil` when the window can't be drawn to now.
    public func nextTarget() -> PresentationTarget? {
        guard let drawable = layer.nextDrawable() else { return nil }
        return PresentationTarget(texture: drawable.texture, drawable: drawable)
    }
}
