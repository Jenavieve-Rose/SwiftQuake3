// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation

/// A parser of one material's definition (`ParseShader`, `tr_shader.c`).
///
/// It accepts and refuses what id's parser does, with the same warnings. ``MaterialLibrary`` makes one for each
/// definition and calls ``parse()`` once. The stages are in `MaterialParser+Stages.swift`, and the movements of
/// images and surfaces in `MaterialParser+Movements.swift`.
struct MaterialParser {
    /// The reader of the definition.
    var reader: MaterialReader

    /// The definition so far.
    var definition: MaterialDefinition

    /// Returns whether an image of a name can be loaded.
    let imageExists: (String) -> Bool

    /// A Boolean value that indicates whether images named from here on get smaller versions.
    private(set) var hasMipmaps = true

    /// A Boolean value that indicates whether the setting for coarser images applies to those named from here on.
    private(set) var canBeReduced = true

    /// The sky so far, whose boxes may be named by a directive that fails later.
    private var sky = MaterialSky()

    /// The image a stage named that couldn't be found, which made the material unusable; `nil` until then.
    var missingImage: MaterialImage?

    /// Creates a parser.
    ///
    /// - Parameters:
    ///   - name: The material's name.
    ///   - reader: A reader behind the name.
    ///   - imageExists: Returns whether an image of a name can be loaded.
    init(name: String, reader: MaterialReader, imageExists: @escaping (String) -> Bool) {
        definition = MaterialDefinition(name: name)
        self.reader = reader
        self.imageExists = imageExists
    }

    /// The material's name, for warnings.
    var name: String { definition.name }

    /// Parses the definition.
    ///
    /// - Returns: The material, which says itself whether it is usable.
    mutating func parse() -> MaterialDefinition {
        do {
            try parseBody()
            definition.isUsable = true
        } catch {
            definition.isUsable = false
        }
        definition.warnings = reader.warnings
        return definition
    }

    /// Parses everything between the outer braces.
    ///
    /// - Throws: `UnusableMaterial` when id would show its placeholder.
    private mutating func parseBody() throws(UnusableMaterial) {
        let opening = reader.nextOnAnyLine() ?? ""
        guard opening.gameBytes.first == UInt8(ascii: "{") else {
            throw unusable("WARNING: expecting '{', found '\(opening)' instead in shader '\(name)'")
        }
        while true {
            guard let word = reader.nextOnAnyLine() else {
                throw unusable("WARNING: no concluding '}' in shader \(name)")
            }
            // Only the first byte of a brace counts.
            switch word.gameBytes.first {
            case UInt8(ascii: "}"):
                // Without stages a material is only good for a sky or a fog.
                guard !definition.stages.isEmpty || definition.sky != nil || definition.contentFlags.contains(.fog)
                else { throw UnusableMaterial() }
                return
            case UInt8(ascii: "{"):
                // id writes past its table here.
                guard definition.stages.count < MaterialDefinition.maximumStageCount else {
                    throw unusable("WARNING: too many stages in shader '\(name)'")
                }
                definition.stages.append(try parseStage())
            default:
                try parseDirective(word)
            }
        }
    }

    /// Parses a directive outside the stages.
    ///
    /// - Parameter word: The directive's first word.
    /// - Throws: `UnusableMaterial` when the directive is unknown or is a fog with a mistake in it.
    private mutating func parseDirective(_ word: String) throws(UnusableMaterial) {
        switch word.lowercasedASCII {
        case "q3map_sun": parseSun()
        case "deformvertexes": parseDeform()
        case "clamptime": if let time = reader.next() { definition.clampTime = time.floatPrefix }
        case "surfaceparm": parseSurfaceParameter()
        case "nomipmaps": (hasMipmaps, canBeReduced) = (false, false)
        case "nopicmip": canBeReduced = false
        case "polygonoffset": definition.hasPolygonOffset = true
        case "entitymergable": definition.isEntityMergeable = true
        case "fogparms": try parseFog()
        case "portal": definition.sort = MaterialSort.portal
        case "skyparms": parseSky()
        // A light's strength matters only to the map compiler.
        case "light": _ = reader.next()
        case "cull": parseCulling()
        case "sort": parseSort()
        // These are for the map editor and the map compiler.
        case "tesssize": reader.skipRestOfLine()
        case let word where word.hasPrefix("qer") || word.hasPrefix("q3map"): reader.skipRestOfLine()
        default: throw unusable("WARNING: unknown general shader parameter '\(word)' in '\(name)'")
        }
    }

    /// Parses `q3map_sun <red> <green> <blue> <strength> <degrees> <elevation>`.
    ///
    /// Words left out count as 0.
    private mutating func parseSun() {
        var values: [Float] = []
        for _ in 0..<6 { values.append(reader.next()?.floatPrefix ?? 0) }
        let colour = Vector3(values[0], values[1], values[2])
        let degrees = Float(Double(values[4] / 180) * Double.pi)
        let elevation = Float(Double(values[5] / 180) * Double.pi)
        let (turn, tilt) = (Double(degrees), Double(elevation))
        definition.sun = MaterialSun(
            light: colour.normalized * values[3],
            direction: Vector3(Float(cos(turn) * cos(tilt)), Float(sin(turn) * cos(tilt)), Float(sin(tilt))))
    }

    /// Parses `fogParms ( <red> <green> <blue> ) <distance>`.
    ///
    /// - Throws: `UnusableMaterial` when the colour has a mistake in it.
    private mutating func parseFog() throws(UnusableMaterial) {
        var fog = definition.fog ?? MaterialFog(colour: .zero)
        guard reader.readVector(into: &fog.colour, for: name) else { throw UnusableMaterial() }
        if let depth = reader.number(orWarn: "WARNING: missing parm for 'fogParms' keyword in shader '\(name)'") {
            fog.depthForOpaque = depth
            // Old scripts go on with the direction of a gradient.
            reader.skipRestOfLine()
        }
        definition.fog = fog
    }

    /// Parses `skyParms <far box> <cloud height> <near box>` (`ParseSkyParms`).
    ///
    /// A box can be `-`, for none.
    private mutating func parseSky() {
        let warning = "WARNING: 'skyParms' missing parameter in shader '\(name)'"
        guard let outerBox = reader.next() else { return reader.warn(warning) }
        if outerBox != "-" { sky.outerBox = skyBox(outerBox, isClamped: true) }
        guard let height = reader.number(orWarn: warning) else { return }
        sky.cloudHeight = height == 0 ? 512 : height
        guard let innerBox = reader.next() else { return reader.warn(warning) }
        if innerBox != "-" { sky.innerBox = skyBox(innerBox, isClamped: false) }
        definition.sky = sky
    }

    /// Returns the six images of a sky box.
    ///
    /// - Parameters:
    ///   - box: The start of the images' names.
    ///   - isClamped: `true` to repeat only the images' edges.
    /// - Returns: The images in the order of ``MaterialSky/outerBox``.
    private func skyBox(_ box: String, isClamped: Bool) -> [MaterialImage] {
        MaterialSky.sideSuffixes.map { suffix in
            let path = String(gameBytes: "\(box)_\(suffix).tga".gameBytes.prefix(GamePath.maximumLength - 1))
            return MaterialImage(
                imageExists(path) ? .file(path) : .placeholder(missing: path), hasMipmaps: true, canBeReduced: true,
                isClamped: isClamped)
        }
    }

    /// Parses `cull <side>`.
    private mutating func parseCulling() {
        guard let side = reader.next() else {
            return reader.warn("WARNING: missing cull parms in shader '\(name)'")
        }
        switch side.lowercasedASCII {
        case "none", "twosided", "disable": definition.culling = .none
        case "back", "backside", "backsided": definition.culling = .front
        default: reader.warn("WARNING: invalid cull parm '\(side)' in shader '\(name)'")
        }
    }

    /// Parses `sort <name or number>` (`ParseSort`).
    private mutating func parseSort() {
        guard let order = reader.next() else {
            return reader.warn("WARNING: missing sort parameter in shader '\(name)'")
        }
        definition.sort =
            switch order.lowercasedASCII {
            case "portal": MaterialSort.portal
            case "sky": MaterialSort.sky
            case "opaque": MaterialSort.opaque
            case "decal": MaterialSort.decal
            case "seethrough": MaterialSort.seeThrough
            case "banner": MaterialSort.banner
            case "additive": MaterialSort.additive
            case "nearest": MaterialSort.nearest
            case "underwater": MaterialSort.underwater
            default: order.floatPrefix
            }
    }

    /// Parses `surfaceparm <name>` (`ParseSurfaceParm`).
    ///
    /// An unknown or missing name is ignored.
    private mutating func parseSurfaceParameter() {
        guard let parameter = reader.next().flatMap({ SurfaceParameter.named($0) }) else { return }
        definition.surfaceFlags.formUnion(parameter.surface)
        definition.contentFlags.formUnion(parameter.contents)
    }

    /// Adds a warning and returns the error that ends the parsing.
    ///
    /// - Parameter message: What is wrong, in id's words.
    /// - Returns: The error, ready to throw.
    mutating func unusable(_ message: String) -> UnusableMaterial {
        reader.warn(message)
        return UnusableMaterial()
    }
}
