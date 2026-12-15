// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game

/// The screen and renderer as a module sees them (`glconfig_t`, `tr_types.h`).
///
/// ``SceneRenderer/beginRegistration()`` gives one; the cgame and the user interface copy it with `GetGlconfig`,
/// and the client scales the 640 by 480 virtual screen to ``width`` by ``height``.
///
/// ```swift
/// let configuration = renderer.beginRegistration()
/// let horizontalScale = Float(configuration.width) / 640
/// ```
public struct RendererConfiguration: Equatable, Sendable {
    /// The size of id's structure in a module's memory, in bytes.
    public static let size = 11_332

    /// The renderer's name (`renderer_string`).
    public var rendererName = ""

    /// The graphics vendor's name (`vendor_string`).
    public var vendorName = ""

    /// The graphics driver's version (`version_string`).
    public var versionName = ""

    /// The graphics extensions (`extensions_string`).
    public var extensions = ""

    /// The largest texture's width and height, in pixels.
    public var maximumTextureSize: Int32 = 0

    /// How many textures one pass can blend.
    public var maximumActiveTextures: Int32 = 0

    /// The bits of colour of a pixel.
    public var colourBits: Int32 = 0

    /// The bits of depth of a pixel.
    public var depthBits: Int32 = 0

    /// The bits of stencil of a pixel.
    public var stencilBits: Int32 = 0

    /// What kind of driver it is (`glDriverType_t`).
    public var driverType: Int32 = 0

    /// What kind of hardware it is (`glHardwareType_t`).
    public var hardwareType: Int32 = 0

    /// Whether the screen's gamma can be set: nonzero when it can.
    public var supportsGamma: Int32 = 0

    /// Which texture compression there is (`textureCompression_t`).
    public var textureCompression: Int32 = 0

    /// Whether textures can be added in one pass: nonzero when they can.
    public var canAddTextures: Int32 = 0

    /// The screen's width, in pixels.
    public var width: Int32 = 0

    /// The screen's height, in pixels.
    public var height: Int32 = 0

    /// The screen's width over its height.
    public var windowAspect: Float = 0

    /// How many times a second the screen is drawn.
    public var displayFrequency: Int32 = 0

    /// Whether the picture fills the whole screen: nonzero when it does.
    public var isFullscreen: Int32 = 0

    /// Whether there are pictures for each eye: nonzero when there are.
    public var isStereo: Int32 = 0

    /// Whether a second thread draws: nonzero when one does.
    public var isMultithreaded: Int32 = 0

    /// Creates a configuration with every field empty.
    public init() {}

    /// The bytes of id's structure, each text in its fixed field, ended by a zero.
    public var words: [UInt8] {
        func field(_ text: String, _ size: Int) -> [UInt8] {
            let bytes = Array(text.gameBytes.prefix(size - 1))
            return bytes + [UInt8](repeating: 0, count: size - bytes.count)
        }
        var writer = WordWriter()
        writer.append(raw: field(rendererName, 1024) + field(vendorName, 1024) + field(versionName, 1024))
        writer.append(raw: field(extensions, 8192))
        for value in [
            maximumTextureSize, maximumActiveTextures, colourBits, depthBits, stencilBits, driverType, hardwareType,
            supportsGamma, textureCompression, canAddTextures, width, height,
        ] {
            writer.append(value)
        }
        writer.append(windowAspect)
        for value in [displayFrequency, isFullscreen, isStereo, isMultithreaded] { writer.append(value) }
        return writer.bytes
    }
}
