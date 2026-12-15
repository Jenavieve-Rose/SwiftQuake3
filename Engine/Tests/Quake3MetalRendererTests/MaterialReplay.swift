// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's material registry, run by the steps of `assets-shaders.txt` and written as the rows
/// `Reference/id/assets_shaders.c` writes for id's finished shaders.
///
/// `force` changes the cvars, `initshaders` makes new textures, lightmaps and materials, and `findshader`,
/// `register`, `remap`, `sorted` and `handle` use them. Every step ends with the rows of the materials it made.
///
/// ```swift
/// var replay = try MaterialReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct MaterialReplay {
    /// The folder holding the trace's files, kept so that it lasts as long as the replay; `nil` when the files are
    /// the player's.
    private let workspace: TemporaryWorkspace?

    /// The decoders over the trace's files.
    private let assets: GameAssets

    /// The cvars the next `initshaders` uses.
    private var settings = MaterialSettings()

    /// The registry the last `initshaders` made.
    var registry: MaterialRegistry?

    /// Creates a replay whose files are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws {
        let workspace = try TemporaryWorkspace()
        for step in trace.steps where step.verb == "loose" {
            try workspace.write(Data(step.field(1).gameBytes.dropFirst()), to: step.field(0))
        }
        self.workspace = workspace
        assets = GameAssets(
            files: try GameFileSystem(
                folders: GameFolders(
                    data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))))
    }

    /// Creates a replay over files that exist already.
    ///
    /// - Parameter assets: The decoders.
    init(assets: GameAssets) {
        workspace = nil
        self.assets = assets
    }

    /// Returns a step's expected rows without the file system's own report, which other suites check.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows that ``run(_:)`` must give.
    static func comparable(_ step: ReferenceTrace.Step) -> [[String]] {
        step.verb == "mount" ? [] : step.rows
    }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: `EngineError` from the registry, other than a drop, which becomes an `error` row as in id's.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        if step.verb == "force" {
            force(step.field(0), step.field(1))
            registry?.settings = settings
            return []
        }
        if step.verb == "initshaders" { return try initialise(lightmapCount: step.number(0)) }
        guard var registry else { return [] }
        defer { self.registry = registry }
        let before = registry.count
        var rows: [[String]]
        do {
            switch step.verb {
            case "findshader":
                let handle = try registry.find(
                    step.field(0), lightmap: LightmapSelection(rawIndex: step.number(1)),
                    mipmapsRawImage: step.number(2) != 0)
                rows = [["found", "\(handle.rawValue)"]]
            case "register": rows = [["handle", "\(try Self.register(step, in: &registry).rawValue)"]]
            case "remap":
                try registry.remap(
                    step.field(0), to: step.field(1), timeOffset: step.fields.count > 2 ? step.field(2) : nil)
                rows = Self.remappedRows(registry)
            case "sorted":
                rows = registry.sortedHandles.map { ["sorted", "\($0.rawValue) \(registry[$0].sortedIndex)"] }
            case "handle": rows = [["handle", "\(registry.material(numbered: step.number(0)).rawValue)"]]
            default: return []
            }
        } catch {
            guard case .drop(let message) = error else { throw error }
            return Self.printed(registry.takeNotices()) + [["error", message]]
        }
        rows = Self.printed(registry.takeNotices()) + rows
        for number in before..<registry.count {
            rows += MaterialRows.rows(of: registry[MaterialHandle(rawValue: number)], in: registry)
        }
        return rows
    }

    /// Makes new textures, lightmaps and materials, as `assets_shaders.c` does, and returns every material's rows.
    ///
    /// - Parameter lightmapCount: The number of lightmaps.
    /// - Returns: The rows; what is printed is muted, as in the capture.
    /// - Throws: `EngineError` from the registries.
    private mutating func initialise(lightmapCount: Int) throws -> [[String]] {
        var textures = try TextureRegistry(settings: TextureSettings(), assets: assets)
        var lightmaps: [TextureHandle] = []
        for index in 0..<lightmapCount {
            lightmaps.append(
                try textures.create(
                    "*lightmap\(index)", image: ImageData(width: 2, height: 2, pixels: Array(repeating: 0, count: 16)),
                    isMipmapped: false, allowsPicmip: false, wrap: .clamp))
        }
        _ = textures.takeNotices()
        var registry = try MaterialRegistry(
            settings: settings, textures: textures, library: try assets.materials(), lightmaps: lightmaps)
        registry.startCinematic = { _ in 0 }
        _ = registry.takeNotices()
        self.registry = registry
        return (0..<registry.count).flatMap {
            MaterialRows.rows(of: registry[MaterialHandle(rawValue: $0)], in: registry)
        }
    }

    /// Runs a `register` step: `2d`, `nomip`, or `lightmap` with an index.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - registry: The registry.
    /// - Returns: The handle the call gave.
    /// - Throws: `EngineError` from the registry.
    private static func register(
        _ step: ReferenceTrace.Step, in registry: inout MaterialRegistry
    ) throws(EngineError) -> MaterialHandle {
        switch step.field(0) {
        case "2d": try registry.register(step.field(1))
        case "nomip": try registry.registerWithoutMipmaps(step.field(1))
        default: try registry.register(step.field(1), lightmap: LightmapSelection(rawIndex: step.number(2)))
        }
    }

    /// Returns a `remapped` row for every material that is remapped or has a time offset.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The rows: handle, the material drawn instead or -1, and the time offset's bits.
    private static func remappedRows(_ registry: MaterialRegistry) -> [[String]] {
        (0..<registry.count).compactMap { number in
            let material = registry[MaterialHandle(rawValue: number)]
            guard material.remapped != nil || material.timeOffset != 0 else { return nil }
            let bits = material.timeOffset.bitPattern.eightHexadecimalDigits
            return ["remapped", "\(number) \(material.remapped?.rawValue ?? -1) \(bits)"]
        }
    }

    /// Returns one `print` row of the notices a player sees, as id's capture joins what is printed between rows.
    ///
    /// - Parameter notices: The notices.
    /// - Returns: The row, or none.
    static func printed(_ notices: [ConsoleNotice]) -> [[String]] {
        let text = notices.filter { !$0.isForDevelopers }.map(\.text).joined()
        return text.isEmpty ? [] : [["print", text]]
    }

    /// Sets the setting a cvar stands for; other cvars change nothing here.
    ///
    /// - Parameters:
    ///   - name: The cvar's name.
    ///   - value: Its new value, read as id's `atoi` would.
    private mutating func force(_ name: String, _ value: String) {
        let isOn = (Int(value) ?? 0) != 0
        switch name {
        case "r_detailtextures": settings.usesDetailTextures = isOn
        case "r_vertexLight": settings.usesVertexLighting = isOn
        case "r_uifullscreen": settings.isUserInterfaceFullScreen = isOn
        case "r_ignoreFastPath": settings.ignoresFastPaths = isOn
        default: break
        }
    }
}
