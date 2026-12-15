// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3MetalRenderer

/// Whether this Mac can run the renderer's tests, and the GPU they run on.
///
/// Suites that draw are tagged `.gpu` and enabled only when ``device`` is not `nil`.
///
/// ```swift
/// @Suite(.tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
/// ```
enum GPUSupport {
    /// The system's default GPU when it supports Metal 4; otherwise `nil`.
    static let device: (any MTLDevice)? = try? MetalRenderer.makeDevice()
}
