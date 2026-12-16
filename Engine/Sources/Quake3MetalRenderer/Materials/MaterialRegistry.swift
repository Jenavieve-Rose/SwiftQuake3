// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

/// Every material the renderer has made, and the textures they use (`tr.shaders`, `tr_shader.c`).
///
/// The registry ports id's `R_InitShaders`, `R_FindShader`, the `RE_RegisterShader` calls, `R_RemapShader` and
/// `R_GetShaderByHandle`. A material is made the first time its name is asked for with a ``LightmapSelection``,
/// from its script in ``library``, from an image of that name, or as a default material, and keeps its handle
/// until the renderer restarts. ``sortedHandles`` keeps every material in drawing order as they are added.
/// Messages go to ``takeNotices()``, those of the textures with them in the order id printed them.
///
/// ```swift
/// var registry = try MaterialRegistry(settings: MaterialSettings(), textures: textures, library: library)
/// let crosshair = try registry.register("gfx/2d/crosshaira")
/// let wall = try registry.find("textures/base_wall/concrete", lightmap: .index(0), mipmapsRawImage: true)
/// ```
public struct MaterialRegistry {
    /// The most materials there can be (`MAX_SHADERS`).
    public static let maximumCount = 16_384

    /// The textures the materials sample, which the registry adds to as it finds images.
    public internal(set) var textures: TextureRegistry

    /// The cvars that change how materials are finished; a change applies to materials made after it.
    public var settings: MaterialSettings

    /// The scripts.
    public let library: MaterialLibrary

    /// The map's lightmaps, which ``find(_:lightmap:mipmapsRawImage:)`` uses for ``LightmapSelection/index(_:)``.
    public internal(set) var lightmaps: [TextureHandle]

    /// Starts the film a stage names and returns its number, or `nil` when it can't (`CIN_PlayCinematic`).
    ///
    /// The number picks one of the built-in scratch textures, which the film draws into. Until the client sets
    /// this, no film plays.
    public var startCinematic: @Sendable (String) -> Int? = { _ in nil }

    /// The materials, by handle.
    var materials: [Material] = []

    /// Every material's handle in drawing order (`tr.sortedShaders`).
    public internal(set) var sortedHandles: [MaterialHandle] = []

    /// The handles of the materials with each name, in lower case, newest last.
    var byName: [String: [MaterialHandle]] = [:]

    /// What the registry printed since the last ``takeNotices()``.
    var notices: [ConsoleNotice] = []

    /// Every pipeline key of the materials made so far.
    public internal(set) var pipelineKeys: Set<PipelineKey> = []

    /// The keys first used since the last ``takePendingPipelineKeys()``, in the order they were met.
    var pendingPipelineKeys: [PipelineKey] = []

    /// The material drawn for a handle that is out of range, with the default image (`tr.defaultShader`).
    public let defaultMaterial = MaterialHandle(rawValue: 0)

    /// The marker of stencil shadows (`tr.shadowShader`).
    public let shadowMaterial = MaterialHandle(rawValue: 1)

    /// The material of planar shadows (`tr.projectionShadowShader`), found third by ``init(settings:textures:library:lightmaps:)``.
    public let projectionShadowMaterial = MaterialHandle(rawValue: 2)

    /// The material of flares (`tr.flareShader`), found fourth.
    public let flareMaterial = MaterialHandle(rawValue: 3)

    /// The material of the sun (`tr.sunShader`), found fifth.
    public let sunMaterial = MaterialHandle(rawValue: 4)

    /// Creates the built-in materials and the three the renderer always uses (`R_InitShaders`).
    ///
    /// The default and shadow materials are made by hand; then `projectionShadow`, `flareShader` and `sun` are
    /// found as any other.
    ///
    /// - Parameters:
    ///   - settings: The cvars.
    ///   - textures: The textures, with their built-in images.
    ///   - library: The scripts.
    ///   - lightmaps: The map's lightmaps, if one is loaded.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public init(
        settings: MaterialSettings, textures: TextureRegistry, library: MaterialLibrary,
        lightmaps: [TextureHandle] = []
    ) throws(EngineError) {
        self.settings = settings
        self.textures = textures
        self.library = library
        self.lightmaps = lightmaps
        notices.append(ConsoleNotice("Initializing Shaders\n"))
        var draft = MaterialDraft(name: "<default>", lightmap: .none, handle: defaultMaterial)
        draft.slots[0] = StageSlot(isActive: true, stage: Self.implicitStage(textures.builtIn.defaultTexture))
        _ = add(draft)
        draft = MaterialDraft(name: "<stencil shadow>", lightmap: .none, handle: shadowMaterial)
        draft.slots[0] = StageSlot(isActive: true, stage: Self.implicitStage(textures.builtIn.defaultTexture))
        draft.material.sort = MaterialSort.stencilShadow
        _ = add(draft)
        for name in ["projectionShadow", "flareShader", "sun"] {
            _ = try find(name, lightmap: .none, mipmapsRawImage: true)
        }
    }

    /// Accesses a material.
    ///
    /// - Parameter handle: A handle this registry gave.
    public subscript(handle: MaterialHandle) -> Material { materials[handle.rawValue] }

    /// The number of materials.
    public var count: Int { materials.count }

    /// Sets the map's lightmaps, for the materials found after.
    ///
    /// - Parameter handles: The lightmaps' textures, in the map's order.
    public mutating func useLightmaps(_ handles: [TextureHandle]) { lightmaps = handles }

    /// Returns the material for a number a game module passed, or the default material when it is out of range
    /// (`R_GetShaderByHandle`).
    ///
    /// - Parameter number: The number.
    /// - Returns: The material's handle.
    public mutating func material(numbered number: Int) -> MaterialHandle {
        guard materials.indices.contains(number) else {
            notices.append(ConsoleNotice("R_GetShaderByHandle: out of range hShader '\(number)'\n"))
            return defaultMaterial
        }
        return MaterialHandle(rawValue: number)
    }

    /// Finds or makes the material for a picture on the screen; returns 0 when there is neither a usable script
    /// nor an image (`RE_RegisterShader`).
    ///
    /// - Parameter name: The material's name.
    /// - Returns: The handle, or ``defaultMaterial``.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public mutating func register(_ name: String) throws(EngineError) -> MaterialHandle {
        try register(name, lightmap: .twoDimensional, mipmapsRawImage: true)
    }

    /// Finds or makes the material for a picture on the screen that `r_picmip` doesn't reduce
    /// (`RE_RegisterShaderNoMip`).
    ///
    /// - Parameter name: The material's name.
    /// - Returns: The handle, or ``defaultMaterial``.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public mutating func registerWithoutMipmaps(_ name: String) throws(EngineError) -> MaterialHandle {
        try register(name, lightmap: .twoDimensional, mipmapsRawImage: false)
    }

    /// Finds or makes the material for a lightmap; returns 0 when there is neither a usable script nor an image
    /// (`RE_RegisterShaderLightMap`).
    ///
    /// - Parameters:
    ///   - name: The material's name.
    ///   - lightmap: The light it is made for.
    /// - Returns: The handle, or ``defaultMaterial``.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public mutating func register(_ name: String, lightmap: LightmapSelection) throws(EngineError) -> MaterialHandle {
        try register(name, lightmap: lightmap, mipmapsRawImage: true)
    }

    /// Returns the pipeline keys first used since the last call, and forgets them.
    ///
    /// The renderer compiles them with ``MaterialPipelines/prepare(_:)`` after registering materials or loading a
    /// map, so that no pipeline is made while drawing.
    ///
    /// - Returns: The keys, in the order the materials that use them were made.
    public mutating func takePendingPipelineKeys() -> [PipelineKey] {
        defer { pendingPipelineKeys = [] }
        return pendingPipelineKeys
    }

    /// Returns the texture levels made since the last call, for ``TextureCache/upload(_:)``, and forgets them.
    ///
    /// Materials load their images into ``textures``; the renderer copies them to the GPU after registering
    /// materials or loading a map, as it compiles pipelines.
    ///
    /// ```swift
    /// try cache.upload(registry.takePendingUploads())
    /// ```
    ///
    /// - Returns: The levels, by texture.
    public mutating func takePendingUploads() -> [(TextureHandle, TextureUpload)] {
        textures.takePendingUploads()
    }

    /// Returns what was printed since the last call, and forgets it.
    ///
    /// - Returns: The notices, in order.
    public mutating func takeNotices() -> [ConsoleNotice] {
        defer { notices = [] }
        return notices
    }

    /// Finds or makes a material and returns 0 for a default one, after checking the name's length.
    ///
    /// - Parameters:
    ///   - name: The material's name.
    ///   - lightmap: The light it is made for.
    ///   - mipmapsRawImage: `true` to mipmap and repeat an image without a script.
    /// - Returns: The handle, or ``defaultMaterial``.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func register(
        _ name: String, lightmap: LightmapSelection, mipmapsRawImage: Bool
    ) throws(EngineError) -> MaterialHandle {
        guard name.gameBytes.count < GamePath.maximumLength else {
            notices.append(ConsoleNotice("Shader name exceeds MAX_QPATH\n"))
            return defaultMaterial
        }
        let handle = try find(name, lightmap: lightmap, mipmapsRawImage: mipmapsRawImage)
        return materials[handle.rawValue].isDefault ? defaultMaterial : handle
    }
}

extension MaterialRegistry {
    /// Draws another material in place of every material with a name, and sets the other's time offset
    /// (`R_RemapShader`, `tr_shader.c`).
    ///
    /// The map's `remapshader` keys and the cgame use it. A name that finds no material is looked for as a
    /// lightmapped material first; when either still finds none, a warning is printed and nothing changes.
    /// Remapping a material to itself undoes its remapping.
    ///
    /// - Parameters:
    ///   - name: The name of the materials to replace.
    ///   - newName: The name of the material drawn instead.
    ///   - timeOffset: The new material's time offset as text, read as `atof` does, or `nil` to keep it.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public mutating func remap(_ name: String, to newName: String, timeOffset: String?) throws(EngineError) {
        guard try existingOrLightmapped(name) != nil else {
            return notices.append(ConsoleNotice("WARNING: R_RemapShader: shader \(name) not found\n"))
        }
        guard let new = try existingOrLightmapped(newName) else {
            return notices.append(ConsoleNotice("WARNING: R_RemapShader: new shader \(newName) not found\n"))
        }
        for handle in byName[Self.key(Self.stripped(name))] ?? [] {
            materials[handle.rawValue].remapped = handle == new ? nil : new
        }
        if let timeOffset { materials[new.rawValue].timeOffset = Float(timeOffset.doublePrefix) }
    }

    /// Returns the newest material with a name, made for any light, or registers it for the first lightmap; `nil`
    /// when that gives the default material.
    ///
    /// - Parameter name: The name.
    /// - Returns: The handle, or `nil`.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func existingOrLightmapped(_ name: String) throws(EngineError) -> MaterialHandle? {
        var handle = name.isEmpty ? defaultMaterial : byName[Self.key(Self.stripped(name))]?.last ?? defaultMaterial
        if handle == defaultMaterial { handle = try register(name, lightmap: .index(0)) }
        return handle == defaultMaterial ? nil : handle
    }

    /// Returns a name up to its first dot (`COM_StripExtension`, `q_shared.c`).
    ///
    /// - Parameter name: The name.
    /// - Returns: The name without its extension.
    static func stripped(_ name: String) -> String {
        String(gameBytes: name.gameBytes.prefix { $0 != UInt8(ascii: ".") })
    }

    /// Returns the key of a name in ``byName``: id compared names with `Q_stricmp`.
    ///
    /// - Parameter name: The name.
    /// - Returns: The name in lower case.
    static func key(_ name: String) -> String { name.lowercasedASCII }
}
