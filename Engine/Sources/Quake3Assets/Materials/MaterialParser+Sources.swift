// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The directives that say where a stage's colour, alpha and place come from.
extension MaterialParser {
    /// Parses `rgbGen <source>`.
    ///
    /// - Parameter draft: The stage so far.
    mutating func parseColour(into draft: inout StageDraft) {
        guard let source = reader.next() else {
            return reader.warn("WARNING: missing parameters for rgbGen in shader '\(name)'")
        }
        switch source.lowercasedASCII {
        case "wave":
            reader.readWave(into: &draft.colourWave, for: name)
            draft.colour = .wave(draft.colourWave)
        case "const":
            // id uses whatever is in memory for numbers that are missing. Here they are 0.
            var colour = Vector3.zero
            _ = reader.readVector(into: &colour, for: name)
            let scaled = colour * 255
            draft.colour = .constant(
                SIMD3(Self.byte(Double(scaled.x)), Self.byte(Double(scaled.y)), Self.byte(Double(scaled.z))))
        case "identity": draft.colour = .identity
        case "identitylighting": draft.colour = .identityLighting
        case "entity": draft.colour = .entity
        case "oneminusentity": draft.colour = .oneMinusEntity
        case "vertex":
            draft.colour = .vertex
            if draft.stage.alpha == .identity { draft.stage.alpha = .vertex }
        case "exactvertex": draft.colour = .exactVertex
        case "lightingdiffuse": draft.colour = .lightingDiffuse
        case "oneminusvertex": draft.colour = .oneMinusVertex
        default: reader.warn("WARNING: unknown rgbGen parameter '\(source)' in shader '\(name)'")
        }
    }

    /// Parses `alphaGen <source>`.
    ///
    /// - Parameter draft: The stage so far.
    mutating func parseAlpha(into draft: inout StageDraft) {
        guard let source = reader.next() else {
            return reader.warn("WARNING: missing parameters for alphaGen in shader '\(name)'")
        }
        switch source.lowercasedASCII {
        case "wave":
            reader.readWave(into: &draft.alphaWave, for: name)
            draft.stage.alpha = .wave(draft.alphaWave)
        case "const": draft.stage.alpha = .constant(Self.byte(255 * (reader.next()?.doublePrefix ?? 0)))
        case "identity": draft.stage.alpha = .identity
        case "entity": draft.stage.alpha = .entity
        case "oneminusentity": draft.stage.alpha = .oneMinusEntity
        case "vertex": draft.stage.alpha = .vertex
        case "lightingspecular": draft.stage.alpha = .lightingSpecular
        case "oneminusvertex": draft.stage.alpha = .oneMinusVertex
        case "portal":
            draft.stage.alpha = .portal
            let warning = """
                WARNING: missing range parameter for alphaGen portal in shader '\(name)', defaulting to 256
                """
            definition.portalRange = reader.number(orWarn: warning) ?? 256
        default: reader.warn("WARNING: unknown alphaGen parameter '\(source)' in shader '\(name)'")
        }
    }

    /// Parses `tcGen <source>`.
    ///
    /// - Parameter draft: The stage so far.
    mutating func parseCoordinates(into draft: inout StageDraft) {
        guard let source = reader.next() else {
            return reader.warn("WARNING: missing texgen parm in shader '\(name)'")
        }
        switch source.lowercasedASCII {
        case "environment": draft.stage.coordinates = .environment
        case "lightmap": draft.stage.coordinates = .lightmap
        case "texture", "base": draft.stage.coordinates = .surface
        case "vector":
            _ = reader.readVector(into: &draft.vectors.s, for: name)
            _ = reader.readVector(into: &draft.vectors.t, for: name)
            draft.stage.coordinates = .vectors(draft.vectors.s, draft.vectors.t)
        default: reader.warn("WARNING: unknown texgen parm in shader '\(name)'")
        }
    }

    /// Returns a number as a byte, the way id's compilers turn a number that doesn't fit into one.
    ///
    /// - Parameter value: The number.
    /// - Returns: The lowest byte of its whole part.
    private static func byte(_ value: Double) -> UInt8 {
        guard value.isFinite else { return 0 }
        return UInt8(truncatingIfNeeded: Int32(max(min(value, Double(Int32.max)), Double(Int32.min))))
    }
}
