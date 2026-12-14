// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The port's decoders, run by the steps of an `assets-*` trace and written as the rows id's code gives.
///
/// Errors are the port's own, so ``comparable(_:)`` reduces both sides to what must agree.
///
/// ```swift
/// var replay = try AssetReplay(trace)
/// for step in trace.steps { #expect(replay.run(step) == AssetReplay.comparable(step)) }
/// ```
struct AssetReplay {
    /// The folder the trace's files are in, or `nil` when the files are the player's.
    private let workspace: TemporaryWorkspace?

    /// The decoders under test.
    let assets: GameAssets

    /// The material scripts' contents, set by the step `scripts`.
    private var materials: MaterialLibrary?

    /// The model the last step `model` loaded, for the steps `tag`.
    private var model: ModelLevels?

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

    /// Returns a step's expected rows without what the port words or orders differently.
    ///
    /// An image that stops id's game is only an error here, a sound's fault loses its message, and the materials
    /// are compared by ``materialRows(of:)`` instead.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows that ``run(_:)`` must give.
    static func comparable(_ step: ReferenceTrace.Step) -> [[String]] {
        switch step.verb {
        case "image": step.rows.map { $0[0] == "error" ? ["error"] : $0 }
        case "sound": step.rows.filter { $0[0] != "print" }
        case "materials", "mount": []
        default: step.rows
        }
    }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: The error of scripts that can't be read.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "image": return imageRows(step.field(0))
        case "skin": return skinRows(step.field(0))
        case "sound": return soundRows(step.field(0))
        case "font": return fontRows(size: step.number(0))
        case "model":
            model = assets.model(at: step.field(0)).value
            return model.map(Self.rows) ?? [["levels", "none"]]
        case "tag":
            guard let tag = model?.models.first?.tag(named: step.field(0), frame: step.number(1)) else {
                return [["tag", "none"]]
            }
            return [["tag", [tag.origin.x, tag.origin.y, tag.origin.z, tag.axis.forward.x].bitText]]
        case "scripts": materials = try assets.materials()
        case "material": return materials?.definition(named: step.field(0))?.traceRows ?? [["material", "none"]]
        default: break
        }
        return []
    }

    /// Returns the rows of each material the scripts define.
    ///
    /// - Returns: The rows by the material's name in lower case.
    func materialRows() -> [String: [[String]]] {
        guard let materials else { return [:] }
        return Dictionary(
            uniqueKeysWithValues: materials.names.map { ($0, materials.definition(named: $0)?.traceRows ?? []) })
    }

    /// Returns the rows id's code gave for each material in a step `materials`.
    ///
    /// A material that stops id's game is one that the port can't use.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows by the material's name in lower case.
    static func materialRows(of step: ReferenceTrace.Step) -> [String: [[String]]] {
        var rows: [String: [[String]]] = [:]
        var name = ""
        for row in step.rows {
            if row[0] == "name" {
                name = row[1].lowercasedASCII
                rows[name] = []
            } else {
                // The name of a file that can't exist is cut in silence here.
                if row[1].hasPrefix("Com_sprintf: overflow") { continue }
                rows[name]?.append(
                    contentsOf: row[0] == "error" ? [["print", row[1]], ["material", "unusable"]] : [row])
            }
        }
        return rows
    }

    /// Returns the rows of an image.
    ///
    /// - Parameter path: The image's path.
    /// - Returns: Its size and a checksum of its pixels, after any warning.
    private func imageRows(_ path: String) -> [[String]] {
        let asset = assets.image(at: path)
        guard let image = asset.value else { return asset.warnings.isEmpty ? [["image", "none"]] : [["error"]] }
        let checksum = BlockChecksum.checksum(of: image.pixels).eightHexadecimalDigits
        return asset.warnings.map { ["print", $0 + "\n"] } + [["image", "\(image.width) \(image.height) \(checksum)"]]
    }

    /// Returns the rows of a skin.
    ///
    /// - Parameter path: The skin's path.
    /// - Returns: Each part with its material, then whether the skin is of use.
    private func skinRows(_ path: String) -> [[String]] {
        let surfaces = assets.skin(at: path).value?.surfaces ?? []
        return surfaces.map { ["surface", "\($0.name)|\($0.materialName)"] }
            + [["skin", surfaces.isEmpty ? "default" : "used"]]
    }

    /// Returns the rows of a sound.
    ///
    /// - Parameter path: The sound's path.
    /// - Returns: Its rate, channels, length and a checksum of its samples.
    private func soundRows(_ path: String) -> [[String]] {
        let asset = assets.sound(at: path)
        guard let sound = asset.value else { return [["sound", asset.warnings.isEmpty ? "none" : "bad"]] }
        let checksum = sound.samples.map { UInt16(bitPattern: $0) }.littleEndianChecksum
        return [["sound", "\(sound.sampleRate) \(sound.channelCount) \(sound.samples.count) \(checksum)"]]
    }

    /// Returns the rows of a font.
    ///
    /// - Parameter size: The font's size in points.
    /// - Returns: Each glyph, then the font's scale and path.
    private func fontRows(size: Int) -> [[String]] {
        guard let font = assets.font(ofSize: size).value else { return [] }
        return font.glyphs.map { glyph in
            let numbers = [
                glyph.height, glyph.top, glyph.bottom, glyph.pitch, glyph.advance, glyph.imageWidth, glyph.imageHeight,
            ]
            let corners = [
                glyph.minimumCoordinates.x, glyph.minimumCoordinates.y, glyph.maximumCoordinates.x,
                glyph.maximumCoordinates.y,
            ]
            return [
                "glyph",
                "\(numbers.map(String.init).joined(separator: " ")) \(corners.bitText) \(glyph.materialName)",
            ]
        } + [["font", "\([font.scale].bitText) \(font.name)"]]
    }
}

extension [Float] {
    /// The numbers' bits as traces write them, separated by spaces.
    ///
    /// - Complexity: O(*n*), where *n* is the number of elements.
    var bitText: String { map(\.bitPattern.eightHexadecimalDigits).joined(separator: " ") }
}

extension Array where Element: FixedWidthInteger {
    /// The game's checksum of the numbers as a file holds them.
    ///
    /// - Complexity: O(*n*), where *n* is the number of elements.
    var littleEndianChecksum: String {
        var builder = ByteBuilder()
        for number in self { builder.append(number) }
        return BlockChecksum.checksum(of: [UInt8](builder.data)).eightHexadecimalDigits
    }
}
