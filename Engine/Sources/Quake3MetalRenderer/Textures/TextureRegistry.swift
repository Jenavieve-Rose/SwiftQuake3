// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

/// The renderer's textures by name, made as id made them (`R_InitImages`, `R_FindImageFile`, `R_CreateImage`,
/// `tr_image.c`).
///
/// It does the CPU's half of the work: it finds an image by name, loads it through ``GameAssets``, makes its
/// levels with ``TextureUpload`` and keeps a ``TextureEntry``. The levels wait in ``takePendingUploads()`` until
/// ``TextureCache`` copies them to the GPU. Creating a registry makes the built-in images first.
///
/// A name finds the newest texture created with exactly that name, so the same image asked for with different
/// settings is shared, with a warning when the wrapping differs. What id prints is kept in
/// ``takeNotices()``.
///
/// ```swift
/// var registry = try TextureRegistry(settings: settings, assets: assets)
/// let wall = try registry.find("textures/base_wall/concrete.tga", isMipmapped: true, allowsPicmip: true,
///     wrap: .repeat)
/// try cache.upload(registry.takePendingUploads())
/// ```
public struct TextureRegistry: Sendable {
    /// The most textures there can be (`MAX_DRAWIMAGES`).
    public static let maximumCount = 2_048

    /// The length a name must stay under (`MAX_QPATH`).
    public static let maximumNameLength = 64

    /// The settings the textures are made with.
    ///
    /// ``mappings`` keeps the brightness the registry was created with. The renderer makes a new registry when
    /// the settings change; tests change them in place, as a script can change id's cvars between textures.
    public internal(set) var settings: TextureSettings

    /// The brightness tables made from ``settings``.
    public let mappings: ColorMappings

    /// The built-in textures' handles.
    public private(set) var builtIn: BuiltInTextures

    /// How mipmapped textures are filtered now: ``TextureSettings/textureMode``, which
    /// ``setTextureMode(named:)`` changes.
    public var textureMode: TextureMode { settings.textureMode }

    /// Every texture, by handle.
    public private(set) var entries: [TextureEntry] = []

    /// The game's files, or `nil` when textures are only created from texels.
    private let assets: GameAssets?

    /// The newest texture created with each name (`hashTable`).
    private var newest: [String: TextureHandle] = [:]

    /// The levels made since the last ``takePendingUploads()``.
    private var pending: [(TextureHandle, TextureUpload)] = []

    /// What id would have printed since the last ``takeNotices()``.
    private var notices: [ConsoleNotice] = []

    /// Creates the registry and the built-in images (`R_InitImages`).
    ///
    /// - Parameters:
    ///   - settings: The cvars and display facts, which stay fixed until the renderer restarts.
    ///   - assets: The game's files, for ``find(_:isMipmapped:allowsPicmip:wrap:)``.
    /// - Throws: `EngineError` when a built-in image can't be made, which doesn't happen with id's sizes.
    public init(settings: TextureSettings, assets: GameAssets?) throws(EngineError) {
        self.settings = settings
        self.assets = assets
        mappings = ColorMappings(settings: settings)
        builtIn = BuiltInTextures(
            defaultTexture: TextureHandle(rawValue: 0), white: TextureHandle(rawValue: 0),
            identityLight: TextureHandle(rawValue: 0), scratch: [], dynamicLight: TextureHandle(rawValue: 0),
            fog: TextureHandle(rawValue: 0))
        var handles: [TextureHandle] = []
        for image in BuiltInImage.all(identityLightByte: mappings.identityLightByte) {
            handles.append(
                try create(
                    image.name, image: image.image, isMipmapped: image.isMipmapped, allowsPicmip: image.allowsPicmip,
                    wrap: image.wrap))
        }
        let fog = handles[handles.count - 1]
        entries[fog.rawValue].hasWhiteBorder = true
        builtIn = BuiltInTextures(
            defaultTexture: handles[0], white: handles[1], identityLight: handles[2],
            scratch: Array(handles[3..<(3 + BuiltInImage.scratchCount)]), dynamicLight: handles[handles.count - 2],
            fog: fog)
    }

    /// Accesses a texture's entry.
    ///
    /// - Parameter handle: A handle this registry gave.
    public subscript(handle: TextureHandle) -> TextureEntry { entries[handle.rawValue] }

    /// Finds a texture by name, or loads the image and creates it; returns `nil` when there is no such image
    /// (`R_FindImageFile`).
    ///
    /// A texture already created with the name is returned as it is, whatever was asked; asking with other
    /// wrapping prints a warning, and other mipmap or picmip settings a developer's warning, except for `*white`.
    /// An image that can't be found is tried once more with its extension in upper case, as id did for case-
    /// sensitive file systems.
    ///
    /// - Parameters:
    ///   - name: The image's name, such as `textures/base_wall/concrete.tga`.
    ///   - isMipmapped: `true` for mipmaps.
    ///   - allowsPicmip: `true` to let `r_picmip` halve it.
    ///   - wrap: What it does past its edges.
    /// - Returns: The texture's handle, or `nil`.
    /// - Throws: `EngineError.drop` for a damaged image, or as ``create(_:image:isMipmapped:allowsPicmip:wrap:)``.
    public mutating func find(
        _ name: String, isMipmapped: Bool, allowsPicmip: Bool, wrap: TextureWrap
    ) throws(EngineError) -> TextureHandle? {
        if let handle = newest[name] {
            let entry = self[handle]
            if name != "*white" {
                if entry.isMipmapped != isMipmapped {
                    notices.append(
                        ConsoleNotice("WARNING: reused image \(name) with mixed mipmap parm\n", isForDevelopers: true))
                }
                if entry.allowsPicmip != allowsPicmip {
                    let text = "WARNING: reused image \(name) with mixed allowPicmip parm\n"
                    notices.append(ConsoleNotice(text, isForDevelopers: true))
                }
                if entry.wrap != wrap {
                    notices.append(ConsoleNotice("WARNING: reused image \(name) with mixed glWrapClampMode parm\n"))
                }
            }
            return handle
        }
        var image = try load(name)
        if image == nil {
            let bytes = name.gameBytes
            let alternative = String(gameBytes: Array(bytes.dropLast(3)) + bytes.suffix(3).map(\.uppercasedASCII))
            notices.append(ConsoleNotice("trying \(alternative)...\n"))
            image = try load(alternative)
        }
        guard let image else { return nil }
        return try create(name, image: image, isMipmapped: isMipmapped, allowsPicmip: allowsPicmip, wrap: wrap)
    }

    /// Creates a texture from texels (`R_CreateImage`).
    ///
    /// A name that starts with `*lightmap` makes a lightmap, which keeps no alpha. The new texture becomes the
    /// one its name finds.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - image: The texels.
    ///   - isMipmapped: `true` for mipmaps.
    ///   - allowsPicmip: `true` to let `r_picmip` halve it.
    ///   - wrap: What it does past its edges.
    /// - Returns: The new texture's handle.
    /// - Throws: `EngineError.drop` when the name is too long, there are ``maximumCount`` textures, or the image
    ///   is too wide to resample.
    public mutating func create(
        _ name: String, image: ImageData, isMipmapped: Bool, allowsPicmip: Bool, wrap: TextureWrap
    ) throws(EngineError) -> TextureHandle {
        guard name.gameBytes.count < Self.maximumNameLength else {
            throw EngineError.drop("R_CreateImage: \"\(name)\" is too long\n")
        }
        guard entries.count < Self.maximumCount else { throw EngineError.drop("R_CreateImage: MAX_DRAWIMAGES hit\n") }
        let upload = try TextureUpload(
            image: image, isMipmapped: isMipmapped, allowsPicmip: allowsPicmip,
            isLightmap: name.gameBytes.starts(with: "*lightmap".gameBytes), settings: settings, mappings: mappings)
        let handle = TextureHandle(rawValue: entries.count)
        entries.append(
            TextureEntry(
                name: name, width: image.width, height: image.height, uploadWidth: upload.levels[0].width,
                uploadHeight: upload.levels[0].height, levelCount: upload.levels.count, format: upload.format,
                isMipmapped: isMipmapped, allowsPicmip: allowsPicmip, wrap: wrap))
        newest[name] = handle
        pending.append((handle, upload))
        return handle
    }

    /// Changes how every mipmapped texture is filtered; returns `false` for a name id doesn't know
    /// (`GL_TextureMode`).
    ///
    /// The mode is part of ``settings``, so it outlasts the registry when the renderer restarts, as id's global
    /// filter did.
    ///
    /// - Parameter name: A mode's name, in any case, such as `GL_LINEAR_MIPMAP_LINEAR`.
    /// - Returns: `true` if the mode changed.
    @discardableResult
    public mutating func setTextureMode(named name: String) -> Bool {
        guard let mode = TextureMode(named: name) else {
            notices.append(ConsoleNotice("bad filter name\n"))
            return false
        }
        settings.textureMode = mode
        return true
    }

    /// Returns the levels made since the last call, with their textures' handles, and forgets them.
    ///
    /// - Returns: The levels in the order the textures were created.
    public mutating func takePendingUploads() -> [(TextureHandle, TextureUpload)] {
        defer { pending = [] }
        return pending
    }

    /// Returns what id would have printed since the last call, and forgets it.
    ///
    /// - Returns: The lines, in order.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }

    /// Loads an image, keeping its warnings as notices (`R_LoadImage`).
    ///
    /// - Parameter name: The image's name.
    /// - Returns: The image, or `nil` when there is no such file.
    /// - Throws: `EngineError.drop` with the decoder's message when the file is damaged, as id's decoders stop
    ///   the game.
    private mutating func load(_ name: String) throws(EngineError) -> ImageData? {
        guard let assets else { return nil }
        let asset = assets.image(at: name)
        guard let image = asset.value else {
            if let problem = asset.warnings.first { throw EngineError.drop(problem) }
            return nil
        }
        notices += asset.warnings.map { ConsoleNotice($0 + "\n") }
        return image
    }
}
