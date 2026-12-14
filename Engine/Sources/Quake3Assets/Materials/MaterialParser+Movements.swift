// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The directives that move images and surfaces.
extension MaterialParser {
    /// Parses `deformVertexes <kind> …` (`ParseDeform`).
    ///
    /// A directive with a mistake in it still takes one of the three places.
    mutating func parseDeform() {
        guard let kind = reader.next() else {
            return reader.warn("WARNING: missing deform parm in shader '\(name)'")
        }
        guard definition.deforms.count < MaterialDefinition.maximumDeformCount else {
            return reader.warn("WARNING: MAX_SHADER_DEFORMS in '\(name)'")
        }
        definition.deforms.append(deform(kind))
    }

    /// Parses the values of a deform.
    ///
    /// - Parameter kind: The deform's name.
    /// - Returns: The deform, or ``MaterialDeform/none`` when there is a mistake in it.
    private mutating func deform(_ kind: String) -> MaterialDeform {
        let missing = "WARNING: missing deformVertexes parm in shader '\(name)'"
        switch kind.lowercasedASCII {
        case "projectionshadow": return .projectionShadow
        case "autosprite": return .autosprite
        case "autosprite2": return .autosprite2
        case let kind where kind.hasPrefix("text"):
            let digit = Int(kind.gameBytes.dropFirst(4).first ?? 0) - Int(UInt8(ascii: "0"))
            return .text((0...7).contains(digit) ? digit : 0)
        case "bulge":
            let missing = "WARNING: missing deformVertexes bulge parm in shader '\(name)'"
            return vector(orWarn: missing).map { .bulge(width: $0.x, height: $0.y, speed: $0.z) } ?? .none
        case "wave": return waveDeform(orWarn: missing)
        case "normal":
            guard let amplitude = reader.number(orWarn: missing), let frequency = reader.number(orWarn: missing)
            else { return .none }
            return .normals(amplitude: amplitude, frequency: frequency)
        case "move":
            guard let direction = vector(orWarn: missing) else { return .none }
            var wave = MaterialWave()
            reader.readWave(into: &wave, for: name)
            return .move(direction, wave)
        default:
            reader.warn("WARNING: unknown deformVertexes subtype '\(kind)' found in shader '\(name)'")
            return .none
        }
    }

    /// Parses the values of `deformVertexes wave`.
    ///
    /// - Parameter missing: What to warn of when the first value is missing.
    /// - Returns: The deform.
    private mutating func waveDeform(orWarn missing: String) -> MaterialDeform {
        guard let word = reader.next() else {
            reader.warn(missing)
            return .none
        }
        var spread: Float = 100
        if word.doublePrefix != 0 {
            spread = Float(1 / word.doublePrefix)
        } else {
            reader.warn("WARNING: illegal div value of 0 in deformVertexes command for shader '\(name)'")
        }
        var wave = MaterialWave()
        reader.readWave(into: &wave, for: name)
        return .wave(spread: spread, wave)
    }

    /// Parses three numbers without brackets.
    ///
    /// - Parameter warning: What to warn of when there are too few.
    /// - Returns: The numbers, or `nil` when there are too few.
    private mutating func vector(orWarn warning: String) -> Vector3? {
        var vector = Vector3.zero
        return reader.readNumbers(into: &vector, [\.x, \.y, \.z], orWarn: warning) ? vector : nil
    }

    /// Parses `tcMod <kind> …` (`ParseTexMod`).
    ///
    /// id puts the rest of the line together with spaces and takes it apart again, so words in quotes don't stay
    /// whole.
    ///
    /// - Parameter modifiers: The stage's modifiers, which the new one is added to. A directive with a mistake in
    ///   it still takes one of the four places.
    /// - Throws: `UnusableMaterial` when there is no place left, for which id stops the game.
    mutating func parseTextureModifier(into modifiers: inout [TextureModifier]) throws(UnusableMaterial) {
        var line = ""
        while let word = reader.next() { line += word + " " }
        guard modifiers.count < MaterialStage.maximumModifierCount else {
            throw unusable("ERROR: too many tcMod stages in shader '\(name)'")
        }
        let name = name
        modifiers.append(reader.reading(line) { Self.textureModifier(from: &$0, for: name) })
    }

    /// Parses the values of a texture modifier.
    ///
    /// - Parameters:
    ///   - reader: The reader at the modifier's kind.
    ///   - name: The material's name, for warnings.
    /// - Returns: The modifier, or ``TextureModifier/none`` when there is a mistake in it.
    private static func textureModifier(from reader: inout MaterialReader, for name: String) -> TextureModifier {
        let kind = reader.next() ?? ""
        switch kind.lowercasedASCII {
        case "turb":
            guard let base = reader.number(orWarn: "WARNING: missing tcMod turb parms in shader '\(name)'") else {
                return .none
            }
            var wave = MaterialWave(base: base)
            let warning = "WARNING: missing tcMod turb in shader '\(name)'"
            let isWhole = reader.readNumbers(into: &wave, [\.amplitude, \.phase, \.frequency], orWarn: warning)
            return isWhole ? .turbulence(wave) : .none
        case "scale":
            return pair(from: &reader, orWarn: "WARNING: missing scale parms in shader '\(name)'").map { .scale($0) }
                ?? .none
        case "scroll":
            return pair(from: &reader, orWarn: "WARNING: missing scale scroll parms in shader '\(name)'")
                .map { .scroll($0) } ?? .none
        case "stretch": return stretch(from: &reader, for: name)
        case "transform":
            let warning = "WARNING: missing transform parms in shader '\(name)'"
            guard let row0 = pair(from: &reader, orWarn: warning), let row1 = pair(from: &reader, orWarn: warning),
                let translation = pair(from: &reader, orWarn: warning)
            else { return .none }
            return .transform(row0: row0, row1: row1, translation: translation)
        case "rotate":
            return reader.number(orWarn: "WARNING: missing tcMod rotate parms in shader '\(name)'")
                .map { .rotate($0) } ?? .none
        case "entitytranslate": return .entityTranslate
        default:
            reader.warn("WARNING: unknown tcMod '\(kind)' in shader '\(name)'")
            return .none
        }
    }

    /// Parses the values of `tcMod stretch`.
    ///
    /// - Parameters:
    ///   - reader: The reader at the wave's shape.
    ///   - name: The material's name, for warnings.
    /// - Returns: The modifier, or ``TextureModifier/none`` when a value is missing.
    private static func stretch(from reader: inout MaterialReader, for name: String) -> TextureModifier {
        let warning = "WARNING: missing stretch parms in shader '\(name)'"
        guard let function = reader.next() else {
            reader.warn(warning)
            return .none
        }
        var wave = MaterialWave(function: reader.waveFunction(named: function, for: name))
        let isWhole = reader.readNumbers(into: &wave, [\.base, \.amplitude, \.phase, \.frequency], orWarn: warning)
        return isWhole ? .stretch(wave) : .none
    }

    /// Parses two numbers.
    ///
    /// - Parameters:
    ///   - reader: The reader at the first number.
    ///   - warning: What to warn of when there are too few.
    /// - Returns: The numbers, or `nil` when there are too few.
    private static func pair(from reader: inout MaterialReader, orWarn warning: String) -> SIMD2<Float>? {
        guard let first = reader.number(orWarn: warning), let second = reader.number(orWarn: warning) else {
            return nil
        }
        return SIMD2(first, second)
    }
}
