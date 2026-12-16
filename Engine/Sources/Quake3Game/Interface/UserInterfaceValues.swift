// SPDX-License-Identifier: GPL-2.0-or-later

/// What the renderer can do and the size of its window, as the user interface reads it (`glconfig_t`,
/// `tr_types.h`).
///
/// The client fills one from its renderer when the module asks (`trap_GetGlconfig`). The framework uses the
/// size to fit the 640 by 480 layout to the window and the hardware's kind to pick the menu's background; the
/// driver menu of 13.7b shows the names and the bits.
///
/// ```swift
/// let graphics = services.graphicsConfiguration()
/// let scale = Float(graphics.height) * Float(1.0 / 480.0)
/// ```
public struct GraphicsConfiguration: Equatable, Sendable {
    /// The renderer's name (`renderer_string`).
    public var rendererName = ""

    /// The maker of the graphics driver (`vendor_string`).
    public var vendorName = ""

    /// The driver's version (`version_string`).
    public var versionName = ""

    /// The driver's extensions, separated by spaces (`extensions_string`).
    public var extensions = ""

    /// The largest texture's side, in texels (`maxTextureSize`).
    public var maximumTextureSize: Int32 = 0

    /// The number of textures one pass can blend (`maxActiveTextures`).
    public var maximumActiveTextures: Int32 = 0

    /// The bits of colour of a pixel (`colorBits`).
    public var colourBits: Int32 = 0

    /// The bits of depth of a pixel (`depthBits`).
    public var depthBits: Int32 = 0

    /// The bits of stencil of a pixel (`stencilBits`).
    public var stencilBits: Int32 = 0

    /// What kind of driver it is: 0 a full driver, 1 a stand-alone one, 2 a Voodoo (`glDriverType_t`).
    public var driverType: Int32 = 0

    /// What kind of hardware it is: 0 generic, 1 a Voodoo, 2 a Rendition, 3 a Rage Pro, 4 a Permedia 2
    /// (`glHardwareType_t`).
    public var hardwareType: Int32 = 0

    /// Whether the screen's gamma can be set: nonzero when it can (`deviceSupportsGamma`).
    public var supportsGamma: Int32 = 0

    /// Which texture compression there is (`textureCompression_t`).
    public var textureCompression: Int32 = 0

    /// Whether textures can be added in one pass: nonzero when they can (`textureEnvAddAvailable`).
    public var canAddTextures: Int32 = 0

    /// The window's width, in pixels (`vidWidth`).
    public var width: Int32 = 0

    /// The window's height, in pixels (`vidHeight`).
    public var height: Int32 = 0

    /// The window's width over its height (`windowAspect`).
    public var windowAspect: Float = 0

    /// How many times a second the screen is drawn (`displayFrequency`).
    public var displayFrequency: Int32 = 0

    /// Whether the picture fills the screen: nonzero when it does (`isFullscreen`).
    public var isFullscreen: Int32 = 0

    /// Whether there are pictures for each eye: nonzero when there are (`stereoEnabled`).
    public var isStereo: Int32 = 0

    /// Whether a second thread draws: nonzero when one does (`smpActive`).
    public var isMultithreaded: Int32 = 0

    /// Creates a configuration with every field empty.
    public init() {}
}

/// The connection as the menus see it (`uiClientState_t`, `ui_public.h`).
///
/// The client makes one when the module asks (`trap_GetClientState`); the connection screen and the
/// in-game menu of 13.7c read it.
///
/// ```swift
/// let state = services.clientState()
/// if state.connectionState < 8 { /* still connecting */ }
/// ```
public struct UserInterfaceClientState: Equatable, Sendable {
    /// The client's state, as `connstate_t` numbers it: 0 uninitialised to 8 active.
    public var connectionState: Int32 = 0

    /// The number of connection packets sent to the server so far.
    public var connectPacketCount: Int32 = 0

    /// The player's slot on the server.
    public var clientNumber: Int32 = 0

    /// The server's name, as the player typed it.
    public var serverName = ""

    /// The update server's message.
    public var updateInformation = ""

    /// The server's message, such as why it refused the connection.
    public var message = ""

    /// Creates a state with every field empty.
    public init() {}
}
