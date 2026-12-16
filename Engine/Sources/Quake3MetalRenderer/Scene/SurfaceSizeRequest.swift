// SPDX-License-Identifier: GPL-2.0-or-later
public import Synchronization

/// The size the app's window wants the renderer to draw at, which the next registration applies.
///
/// The app makes one, gives it to ``MetalSceneRenderer/sizeRequest``, and sets ``size`` from the main actor
/// whenever its view's size in pixels changes; the renderer reads it on the client's actor when a registration
/// begins. Nothing else crosses between the two.
///
/// ```swift
/// let request = SurfaceSizeRequest()
/// scene.sizeRequest = request
/// request.size.withLock { $0 = PixelSize(width: 2560, height: 1600) }
/// ```
public final class SurfaceSizeRequest: Sendable {
    /// The size in pixels, or `nil` until the window has one.
    public let size = Mutex<PixelSize?>(nil)

    /// Creates a request with no size.
    public init() {}
}
