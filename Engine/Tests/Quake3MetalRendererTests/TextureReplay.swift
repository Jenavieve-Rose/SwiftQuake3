// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's texture registry, run by the steps of `assets-textures.txt` and written as the rows id's OpenGL
/// calls gave (`Reference/id/assets_textures.c`).
///
/// `glconfig` and `force` change the settings, `initimages` makes a new registry, and `pattern`, `find` and
/// `texturemode` use it. Each level becomes an `upload` row with a checksum of its texels.
///
/// ```swift
/// var replay = try TextureReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == TextureReplay.comparable(step)) }
/// ```
struct TextureReplay {
    /// The folder holding the trace's files, kept so that it lasts as long as the replay; `nil` when the files are
    /// the player's.
    private let workspace: TemporaryWorkspace?

    /// The decoders over the trace's files.
    private let assets: GameAssets

    /// The settings the next `initimages` uses.
    private var settings = TextureSettings()

    /// The registry the last `initimages` made.
    private var registry: TextureRegistry?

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
        switch step.verb {
        case "force":
            force(step.field(0), step.field(1))
            registry?.settings = settings
        case "glconfig":
            settings.isFullscreen = step.number(0) != 0
            settings.colorBits = step.number(1)
            settings.maximumTextureSize = step.number(2)
            settings.deviceSupportsGamma = step.number(3) != 0
            registry?.settings = settings
        case "initimages": return try initialise()
        case "pattern":
            let image = Self.pattern(
                width: step.number(1), height: step.number(2), seed: UInt32(step.number(3)),
                isOpaque: step.field(4) == "opaque")
            return try rows { registry throws(EngineError) in
                try registry.create(
                    step.field(0), image: image, isMipmapped: step.number(5) != 0, allowsPicmip: step.number(6) != 0,
                    wrap: Self.wrap(step.field(7)))
            }
        case "find":
            return try rows { registry throws(EngineError) in
                try registry.find(
                    step.field(0), isMipmapped: step.number(1) != 0, allowsPicmip: step.number(2) != 0,
                    wrap: Self.wrap(step.field(3)))
            }
        case "texturemode":
            guard var registry else { return [] }
            let changed = registry.setTextureMode(named: step.field(0))
            settings.textureMode = registry.textureMode
            var output = Self.printed(registry.takeNotices())
            if changed {
                for entry in registry.entries where entry.isMipmapped {
                    output += Self.filterRows(isMipmapped: true, mode: registry.textureMode)
                }
            }
            self.registry = registry
            return output
        default: break
        }
        return []
    }

    /// Makes a new registry, as `R_InitImages` does, and returns its rows.
    ///
    /// - Returns: The built-in images' uploads, the brightness, the gamma ramp and every image.
    /// - Throws: `EngineError` from the registry.
    private mutating func initialise() throws -> [[String]] {
        var registry = try TextureRegistry(settings: settings, assets: assets)
        // id writes the held values back to r_intensity and r_gamma.
        settings.intensity = registry.mappings.intensity
        settings.gamma = registry.mappings.gamma
        registry.settings = settings
        let mappings = registry.mappings
        var output = uploadRows(&registry)
        let lightBits = mappings.identityLight.bitPattern.eightHexadecimalDigits
        output.append(["light", "\(mappings.overbrightBits) \(mappings.identityLightByte) \(lightBits)"])
        output.append(["gamma", mappings.gammaTable.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()])
        output += registry.entries.indices.map { Self.imageRow(registry, TextureHandle(rawValue: $0)) }
        self.registry = registry
        return output
    }

    /// Runs a change to the registry and returns its rows.
    ///
    /// - Parameter change: The change, which returns the texture it found or made, if any.
    /// - Returns: What was printed, the uploads, then the texture's row; or the error id's game stopped with.
    /// - Throws: `EngineError` other than a drop.
    private mutating func rows(
        _ change: (inout TextureRegistry) throws(EngineError) -> TextureHandle?
    ) throws -> [[String]] {
        guard var registry else { return [] }
        defer { self.registry = registry }
        let handle: TextureHandle?
        do {
            handle = try change(&registry)
        } catch {
            guard case .drop(let message) = error else { throw error }
            return Self.printed(registry.takeNotices()) + [["error", message]]
        }
        let printed = Self.printed(registry.takeNotices())
        return printed + uploadRows(&registry) + [handle.map { Self.imageRow(registry, $0) } ?? ["image", "none"]]
    }

    /// Returns the rows of the levels made since the last call, with each texture's filters and wrapping.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The rows, in the order of id's OpenGL calls.
    private func uploadRows(_ registry: inout TextureRegistry) -> [[String]] {
        var output: [[String]] = []
        for (handle, upload) in registry.takePendingUploads() {
            let entry = registry[handle]
            for (level, image) in upload.levels.enumerated() {
                let checksum = BlockChecksum.checksum(of: image.pixels).eightHexadecimalDigits
                let size = "\(image.width) \(image.height)"
                output.append(["upload", "\(level) \(size) \(Self.name(upload.format)) \(checksum)"])
            }
            output += Self.filterRows(isMipmapped: entry.isMipmapped, mode: registry.textureMode)
            let wrap = entry.wrap == .clamp ? "clamp" : "repeat"
            output += [["parameter", "wrap_s \(wrap)"], ["parameter", "wrap_t \(wrap)"]]
            if entry.hasWhiteBorder { output.append(["border", "1 1 1 1"]) }
        }
        return output
    }

    /// Returns the rows of a texture's filters.
    ///
    /// - Parameters:
    ///   - isMipmapped: `true` for a texture that follows the mode.
    ///   - mode: The registry's mode.
    /// - Returns: The minification row, then the magnification row.
    private static func filterRows(isMipmapped: Bool, mode: TextureMode) -> [[String]] {
        guard isMipmapped else { return [["parameter", "min linear"], ["parameter", "mag linear"]] }
        let minification = mode.rawValue.lowercased().replacingOccurrences(of: "gl_", with: "")
        let magnification = mode.magnifiesLinearly ? "linear" : "nearest"
        return [["parameter", "min \(minification)"], ["parameter", "mag \(magnification)"]]
    }

    /// Returns an `image` row: the handle, name, sizes, format, mipmaps, picmip and wrapping.
    ///
    /// - Parameters:
    ///   - registry: The registry.
    ///   - handle: The texture.
    /// - Returns: The row.
    private static func imageRow(_ registry: TextureRegistry, _ handle: TextureHandle) -> [String] {
        let entry = registry[handle]
        let fields: [Any] = [
            handle.rawValue, entry.name, entry.width, entry.height, entry.uploadWidth, entry.uploadHeight,
            name(entry.format), entry.isMipmapped ? 1 : 0, entry.allowsPicmip ? 1 : 0,
            entry.wrap == .clamp ? "clamp" : "repeat",
        ]
        return ["image", fields.map { "\($0)" }.joined(separator: " ")]
    }

    /// Returns the `print` rows of the notices a player sees.
    ///
    /// - Parameter notices: The notices.
    /// - Returns: The rows, without developers' notices.
    private static func printed(_ notices: [ConsoleNotice]) -> [[String]] {
        notices.filter { !$0.isForDevelopers }.map { ["print", $0.text] }
    }

    /// Returns the name `assets_textures.c` gives a format.
    ///
    /// - Parameter format: The format.
    /// - Returns: Its name, such as `rgba8`.
    private static func name(_ format: TextureFormat) -> String {
        switch format {
        case .rgb: "rgb"
        case .rgba: "rgba"
        case .rgb8: "rgb8"
        case .rgba8: "rgba8"
        case .rgb5: "rgb5"
        case .rgba4: "rgba4"
        }
    }

    /// Returns the wrapping a step names.
    ///
    /// - Parameter name: `clamp` or `repeat`.
    /// - Returns: The wrapping.
    private static func wrap(_ name: String) -> TextureWrap { name == "clamp" ? .clamp : .repeat }

    /// Sets the setting a cvar stands for; other cvars change nothing here.
    ///
    /// - Parameters:
    ///   - name: The cvar's name.
    ///   - value: Its new value, read as id's `atoi` or `atof` would.
    private mutating func force(_ name: String, _ value: String) {
        let number = Int(value) ?? 0
        switch name {
        case "r_picmip": settings.picmip = number
        case "r_roundImagesDown": settings.roundsImagesDown = number != 0
        case "r_simpleMipMaps": settings.usesSimpleMipMaps = number != 0
        case "r_colorMipLevels": settings.colorsMipLevels = number != 0
        case "r_texturebits": settings.textureBits = number
        case "r_overBrightBits": settings.overBrightBits = number
        case "r_intensity": settings.intensity = Float(value) ?? 0
        case "r_gamma": settings.gamma = Float(value) ?? 0
        default: break
        }
    }

    /// Returns the texels `assets_textures.c` makes from a seed.
    ///
    /// Byte `k` is bits 13 to 20 of `k × 2654435761 + seed × 40503` in 32 bits; alpha is 255 when `isOpaque`.
    ///
    /// - Parameters:
    ///   - width: The width in texels.
    ///   - height: The height in texels.
    ///   - seed: The seed.
    ///   - isOpaque: `true` for alpha of 255.
    /// - Returns: The image.
    static func pattern(width: Int, height: Int, seed: UInt32, isOpaque: Bool) -> ImageData {
        let pixels = (0..<UInt32(width * height * 4)).map { index in
            let byte = UInt8(truncatingIfNeeded: (index &* 2_654_435_761 &+ seed &* 40_503) >> 13)
            return isOpaque && index % 4 == 3 ? 255 : byte
        }
        return ImageData(width: width, height: height, pixels: pixels)
    }
}
