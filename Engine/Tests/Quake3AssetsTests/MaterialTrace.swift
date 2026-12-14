// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport

extension MaterialDefinition {
    /// The material as a trace of `ParseShader` writes it: id's numbers for each choice, and floats as bits.
    ///
    /// - Complexity: O(*n*), where *n* is the size of the definition.
    var traceRows: [[String]] {
        var rows: [[String]] = []
        // id prints a message at a time, and a trace joins those that follow each other.
        if !warnings.isEmpty { rows.append(["print", warnings.map { $0.message + "\n" }.joined()]) }
        rows.append(["material", isUsable ? "usable" : "unusable"])
        if let sun { rows.append(["sun", (sun.light.numbers + sun.direction.numbers).bitText]) }
        guard isUsable else { return rows }
        let cullNumber = [Culling.back: 0, .front: 1, .none: 2][culling] ?? -1
        let flags = "\(surfaceFlags.rawValue.eightHexadecimalDigits) \(contentFlags.rawValue.eightHexadecimalDigits)"
        let last = "\([portalRange, clampTime].bitText) \(hasPolygonOffset.digit)\(isEntityMergeable.digit)"
        rows.append(["general", "\([sort].bitText) \(cullNumber) \(flags) \(last)"])
        rows.append(["fog", ((fog?.colour ?? .zero).numbers + [fog?.depthForOpaque ?? 0]).bitText])
        if let sky {
            rows.append(["sky", [sky.cloudHeight].bitText])
            for side in 0..<6 {
                let outer = side < sky.outerBox.count ? sky.outerBox[side].traceText : "none"
                let inner = side < sky.innerBox.count ? sky.innerBox[side].traceText : "none"
                rows.append(["box", "\(outer) \(inner)"])
            }
        }
        return rows + deforms.map { ["deform", $0.traceText] } + stages.flatMap(\.traceRows)
    }
}

extension MaterialStage {
    /// The stage's rows.
    ///
    /// - Complexity: O(*n*), where *n* is the number of images and texture modifiers.
    fileprivate var traceRows: [[String]] {
        var rows = [["stage", "\(stateBits.eightHexadecimalDigits) \(isDetail.digit)\(usesLightmap.digit)"]]
        rows.append(["rgb", colour.traceText])
        rows.append(["alpha", alpha.traceText])
        rows.append(["tcgen", coordinates?.traceText ?? "0"])
        rows += textureModifiers.map { ["tcmod", $0.traceText] }
        if let videoName { rows.append(["film", videoName]) }
        let names = videoName != nil && images.isEmpty ? ["*film"] : images.map(\.traceText)
        rows.append(["images", "\(names.count) \([imagesPerSecond].bitText)"])
        return rows + names.map { ["image", $0] }
    }

    /// The `GLS_` bits of `tr_local.h`.
    private var stateBits: UInt32 {
        let sources: [BlendFactor: UInt32] = [
            .zero: 0x1, .one: 0x2, .destinationColour: 0x3, .oneMinusDestinationColour: 0x4, .sourceAlpha: 0x5,
            .oneMinusSourceAlpha: 0x6, .destinationAlpha: 0x7, .oneMinusDestinationAlpha: 0x8,
            .sourceAlphaSaturated: 0x9,
        ]
        let destinations: [BlendFactor: UInt32] = [
            .zero: 0x10, .one: 0x20, .sourceColour: 0x30, .oneMinusSourceColour: 0x40, .sourceAlpha: 0x50,
            .oneMinusSourceAlpha: 0x60, .destinationAlpha: 0x70, .oneMinusDestinationAlpha: 0x80,
        ]
        let tests: [AlphaTest: UInt32] = [
            .greaterThanZero: 0x1000_0000, .lessThanHalf: 0x2000_0000, .atLeastHalf: 0x4000_0000,
        ]
        return (sourceBlend.flatMap { sources[$0] } ?? 0) | (destinationBlend.flatMap { destinations[$0] } ?? 0)
            | (alphaTest.flatMap { tests[$0] } ?? 0) | (writesDepth ? 0x100 : 0) | (requiresEqualDepth ? 0x20000 : 0)
    }
}

extension MaterialImage {
    /// The image's name with its three flags, or the name of one the engine makes.
    fileprivate var traceText: String {
        switch source {
        case .lightmap: "*lightmap"
        case .white: "*white"
        case .placeholder: "*default"
        case .file(let name) where name.hasPrefix("*"): name
        case .file(let name): "\(name):\(hasMipmaps.digit)\(canBeReduced.digit)\(isClamped.digit)"
        }
    }
}

extension MaterialWave {
    /// The wave's `genFunc_t` and its four numbers.
    fileprivate var traceText: String {
        let numbers: [Function: Int] = [
            .sine: 1, .square: 2, .triangle: 3, .sawtooth: 4, .inverseSawtooth: 5, .noise: 6,
        ]
        return "\(function.flatMap { numbers[$0] } ?? 0) \([base, amplitude, phase, frequency].bitText)"
    }
}

extension MaterialDeform {
    /// The deform's kind and numbers.
    fileprivate var traceText: String {
        switch self {
        case .none: "0"
        case .wave(let spread, let wave): "wave \([spread].bitText) \(wave.traceText)"
        case .normals(let amplitude, let frequency): "normals \([amplitude, frequency].bitText)"
        case .bulge(let width, let height, let speed): "bulge \([width, height, speed].bitText)"
        case .move(let vector, let wave): "move \(vector.numbers.bitText) \(wave.traceText)"
        case .projectionShadow: "5"
        case .autosprite: "6"
        case .autosprite2: "7"
        case .text(let number): "\(8 + number)"
        }
    }
}

extension TextureModifier {
    /// The modifier's kind and numbers.
    fileprivate var traceText: String {
        switch self {
        case .none: "0"
        case .turbulence(let wave): "turb \(wave.traceText)"
        case .scale(let scale): "scale \([scale.x, scale.y].bitText)"
        case .scroll(let speed): "scroll \([speed.x, speed.y].bitText)"
        case .stretch(let wave): "stretch \(wave.traceText)"
        case .transform(let row0, let row1, let translation):
            "transform \([row0.x, row0.y, row1.x, row1.y, translation.x, translation.y].bitText)"
        case .rotate(let speed): "rotate \([speed].bitText)"
        case .entityTranslate: "7"
        }
    }
}

extension TextureCoordinates {
    /// The source's `texCoordGen_t`, with its vectors.
    fileprivate var traceText: String {
        switch self {
        case .lightmap: "2"
        case .surface: "3"
        case .environment: "4"
        case .vectors(let first, let second): "vector \((first.numbers + second.numbers).bitText)"
        }
    }
}

extension ColourSource {
    /// The source's `colorGen_t`, with its wave or colour.
    fileprivate var traceText: String {
        switch self {
        case .identityLighting: "1"
        case .identity: "2"
        case .entity: "3"
        case .oneMinusEntity: "4"
        case .exactVertex: "5"
        case .vertex: "6"
        case .oneMinusVertex: "7"
        case .wave(let wave): "wave \(wave.traceText)"
        case .lightingDiffuse: "9"
        case .constant(let colour): "const \(colour.x) \(colour.y) \(colour.z)"
        }
    }
}

extension AlphaSource {
    /// The source's `alphaGen_t`, with its wave or value.
    fileprivate var traceText: String {
        switch self {
        case .identity: "0"
        case .skip: "1"
        case .entity: "2"
        case .oneMinusEntity: "3"
        case .vertex: "4"
        case .oneMinusVertex: "5"
        case .lightingSpecular: "6"
        case .wave(let wave): "wave \(wave.traceText)"
        case .portal: "8"
        case .constant(let value): "const \(value)"
        }
    }
}

extension Vector3 {
    /// The vector's three numbers.
    fileprivate var numbers: [Float] { [x, y, z] }
}

extension Bool {
    /// The value as C writes it, 1 or 0.
    fileprivate var digit: Int { self ? 1 : 0 }
}
