// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
public import Quake3Commands
public import Quake3Foundation

/// The renderer's skins by handle: for each, the material each named model surface takes (`tr.skins`,
/// `tr_image.c`).
///
/// Handle 0 is the default skin, which has one surface with no name and the default material (`R_InitSkins`).
/// ``register(_:loading:materials:notices:)`` reads a `.skin` file, or makes a skin of one material from any
/// other name. A skin that ends up with no surfaces keeps its handle but is answered with 0, as id's did.
///
/// ```swift
/// var skins = RenderSkins()
/// let red = try skins.register(
///     "models/players/sarge/upper_red.skin", loading: { try assets.files.contents(of: $0) },
///     materials: &registry, notices: &notices)
/// let torso = skins.material(forSurface: "u_torso", in: red, default: registry.defaultMaterial)
/// ```
public struct RenderSkins: Sendable {
    /// One surface name and the material it takes (`skinSurface_t`).
    public struct Surface: Equatable, Sendable {
        /// The surface's name, in lower case; empty for a skin made from one material's name.
        public let name: String

        /// The material.
        public let material: MaterialHandle
    }

    /// The most skins id holds, the default one included (`MAX_SKINS`).
    public static let maximumCount = 1024

    /// The skins in handle order: each name and its surfaces.
    private var skins: [(name: String, surfaces: [Surface])] = []

    /// Creates the list with only the default skin.
    ///
    /// - Parameter defaultMaterial: The default material, which the default skin's one surface takes.
    public init(defaultMaterial: MaterialHandle = MaterialHandle(rawValue: 0)) {
        skins = [("<default skin>", [Surface(name: "", material: defaultMaterial)])]
    }

    /// The number of handles given out, the default skin's included (`tr.numSkins`).
    public var count: Int { skins.count }

    /// Returns the surfaces of the skin with handle `handle`, or `nil` for a handle id wouldn't use.
    ///
    /// The renderer only uses a skin whose handle is above 0 and below ``count``; others mean the model's own
    /// materials.
    ///
    /// - Parameter handle: The handle.
    /// - Returns: The skin's surfaces, or `nil`.
    public func surfaces(of handle: Int32) -> [Surface]? {
        handle > 0 && Int(handle) < skins.count ? skins[Int(handle)].surfaces : nil
    }

    /// Returns the name of the skin with handle `handle`, for warnings.
    ///
    /// - Parameter handle: A handle from 0 to ``count`` − 1.
    /// - Returns: The name.
    public func name(of handle: Int32) -> String { skins[Int(handle)].name }

    /// Every skin's name and surfaces by handle, the default skin first (`tr.skins`), which `skinlist` prints.
    ///
    /// A skin whose file named no surfaces, or couldn't be read, has none.
    var listing: [(name: String, surfaces: [Surface])] { skins }

    /// Returns the handle of a skin, reading or making it the first time its name is asked for
    /// (`RE_RegisterSkin`, `tr_image.c`).
    ///
    /// Names are compared without regard to case. A name not ending in `.skin` makes a skin of one surface with no
    /// name and the material of that name. A `.skin` file gives a material to each surface it names, skipping
    /// tags; a missing file, or one naming no surfaces, gives 0 but keeps its handle.
    ///
    /// - Parameters:
    ///   - name: The skin's path, or a material's name.
    ///   - read: Called with the path of a `.skin` file; returns its bytes, or `nil` when there is no such file.
    ///   - materials: The registry the skin's materials are found in.
    ///   - notices: Where id's messages are added.
    /// - Returns: The handle, or 0.
    /// - Throws: `EngineError.drop` when a material's image is damaged.
    public mutating func register(
        _ name: String, loading read: (String) throws(MalformedDataError) -> [UInt8]?,
        materials: inout MaterialRegistry, notices: inout [ConsoleNotice]
    ) throws(EngineError) -> Int32 {
        guard !name.isEmpty else {
            notices.append(ConsoleNotice("Empty name passed to RE_RegisterSkin\n"))
            return 0
        }
        guard name.gameBytes.count < GamePath.maximumLength else {
            notices.append(ConsoleNotice("Skin name exceeds MAX_QPATH\n"))
            return 0
        }
        if let index = skins.indices.dropFirst().first(where: { skins[$0].name.matchesIgnoringCase(name) }) {
            return skins[index].surfaces.isEmpty ? 0 : Int32(index)
        }
        guard skins.count < Self.maximumCount else {
            notices.append(ConsoleNotice("WARNING: RE_RegisterSkin( '\(name)' ) MAX_SKINS hit\n"))
            return 0
        }
        let handle = skins.count
        skins.append((name, []))
        guard name.gameBytes.suffix(5).elementsEqual(".skin".utf8) else {
            let material = try materials.find(name, lightmap: .none, mipmapsRawImage: true)
            skins[handle].surfaces = [Surface(name: "", material: material)]
            return Int32(handle)
        }
        let contents: [UInt8]?
        do {
            contents = try read(name)
        } catch {
            contents = nil
        }
        guard let contents else { return 0 }
        var surfaces: [Surface] = []
        for surface in SkinFile(text: contents).surfaces {
            let material = try materials.find(surface.materialName, lightmap: .none, mipmapsRawImage: true)
            surfaces.append(Surface(name: surface.name, material: material))
        }
        skins[handle].surfaces = surfaces
        return surfaces.isEmpty ? 0 : Int32(handle)
    }
}
