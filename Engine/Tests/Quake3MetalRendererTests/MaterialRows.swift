// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The rows `Reference/id/assets_shaders.c` writes for a finished shader, made from the port's ``Material``.
///
/// Stages become id's numbers again: blending, depth and alpha test as `stateBits`, sources as `colorGen_t` and
/// `alphaGen_t`, coordinates as `texCoordGen_t`.
///
/// ```swift
/// let rows = MaterialRows.rows(of: registry[handle], in: registry)
/// ```
enum MaterialRows {
    /// Returns a material's rows: `shader`, the sky's, then each stage's `stage` and `bundle` rows.
    ///
    /// - Parameters:
    ///   - material: The material.
    ///   - registry: Its registry, for the textures' names.
    /// - Returns: The rows.
    static func rows(of material: Material, in registry: MaterialRegistry) -> [[String]] {
        let fields: [String] = [
            "\(material.handle.rawValue)", material.name, "\(material.lightmap.rawIndex)",
            "\(material.isDefault ? 1 : 0)\(material.isExplicit ? 1 : 0)", hex(material.sort.bitPattern),
            "\(cullNumber(material.culling))", "\(material.hasPolygonOffset ? 1 : 0)", "\(material.unfoggedPassCount)",
            "\(multitextureNumber(material.multitexture))", "\(fogPassNumber(material.fogPass))",
            "\(material.sky != nil ? 1 : 0)", iteratorName(material.iterator), "\(material.deforms.count)",
            hex(material.surfaceFlags.rawValue), hex(material.contentFlags.rawValue),
            hex(material.portalRange.bitPattern),
            hex(material.clampTime.bitPattern), "\(material.isEntityMergeable ? 1 : 0)",
        ]
        var rows = [["shader", fields.joined(separator: " ")]]
        if let sky = material.sky {
            rows.append(["sky", hex(sky.cloudHeight.bitPattern)])
            for side in 0..<6 {
                let outer = sky.outerBox.indices.contains(side) ? name(sky.outerBox[side], registry) : "none"
                let inner = sky.innerBox.indices.contains(side) ? name(sky.innerBox[side], registry) : "none"
                rows.append(["box", "\(outer) \(inner)"])
            }
        }
        for stage in material.stages {
            let stageFields = [
                "1", hex(stateBits(stage)), "\(stage.colour?.idNumber ?? 0)", "\(stage.alpha.idNumber)",
                "\(fogAdjustmentNumber(stage.fogAdjustment))", "\(stage.isDetail ? 1 : 0)",
            ]
            rows.append(["stage", stageFields.joined(separator: " ")])
            rows.append(bundleRow(0, stage.bundle, registry))
            if let second = stage.secondBundle, !second.textures.isEmpty { rows.append(bundleRow(1, second, registry)) }
        }
        return rows
    }

    /// Returns id's `stateBits` for a stage's blending, depth and alpha test (`GLS_*`, `tr_local.h`).
    ///
    /// - Parameter stage: The stage.
    /// - Returns: The bits.
    static func stateBits(_ stage: CompiledStage) -> UInt32 {
        var bits: UInt32 = stage.writesDepth ? 0x100 : 0
        if let source = stage.sourceBlend { bits |= sourceBits(source) }
        if let destination = stage.destinationBlend { bits |= destinationBits(destination) }
        switch stage.depthTest {
        case .lessOrEqual: break
        case .equal: bits |= 0x20000
        case .disabled: bits |= 0x10000
        }
        switch stage.alphaTest {
        case nil: break
        case .greaterThanZero: bits |= 0x1000_0000
        case .lessThanHalf: bits |= 0x2000_0000
        case .atLeastHalf: bits |= 0x4000_0000
        }
        return bits
    }

    /// Returns a `bundle` row: the bundle's number, coordinates, lightmap flag, modifiers, images drawn, frame rate,
    /// film flag and the images.
    ///
    /// - Parameters:
    ///   - number: 0 or 1.
    ///   - bundle: The bundle.
    ///   - registry: The registry, for the textures' names.
    /// - Returns: The row.
    private static func bundleRow(_ number: Int, _ bundle: TextureBundle, _ registry: MaterialRegistry) -> [String] {
        let images =
            bundle.textures.count > 1
            ? bundle.textures.map { name($0, registry) }
            : [bundle.textures.first.map { name($0, registry) } ?? "none"]
        let fields = [
            "\(number)", "\(coordinatesNumber(bundle.coordinates))", "\(bundle.isLightmap ? 1 : 0)",
            "\(bundle.modifiers.count)", "\(images.count)", hex(bundle.imagesPerSecond.bitPattern),
            "\(bundle.isVideo ? 1 : 0)",
        ]
        return ["bundle", (fields + images).joined(separator: " ")]
    }

    /// Returns a texture as the capture names it: a built-in's name, or the name and its mipmap, picmip and clamp.
    ///
    /// - Parameters:
    ///   - handle: The texture.
    ///   - registry: The registry.
    /// - Returns: The name.
    private static func name(_ handle: TextureHandle, _ registry: MaterialRegistry) -> String {
        let entry = registry.textures[handle]
        if entry.name.hasPrefix("*") { return entry.name }
        return "\(entry.name):\(entry.isMipmapped ? 1 : 0)\(entry.allowsPicmip ? 1 : 0)\(entry.wrap == .clamp ? 1 : 0)"
    }

    /// Returns eight lower-case hexadecimal digits.
    ///
    /// - Parameter value: The bits.
    /// - Returns: The digits.
    private static func hex(_ value: UInt32) -> String { value.eightHexadecimalDigits }

    /// Returns a source factor's bits (`GLS_SRCBLEND_*`).
    ///
    /// - Parameter factor: The factor.
    /// - Returns: The bits.
    private static func sourceBits(_ factor: BlendFactor) -> UInt32 {
        switch factor {
        case .zero: 1
        case .one: 2
        case .destinationColour: 3
        case .oneMinusDestinationColour: 4
        case .sourceAlpha: 5
        case .oneMinusSourceAlpha: 6
        case .destinationAlpha: 7
        case .oneMinusDestinationAlpha: 8
        case .sourceAlphaSaturated: 9
        case .sourceColour, .oneMinusSourceColour: 0
        }
    }

    /// Returns a destination factor's bits (`GLS_DSTBLEND_*`).
    ///
    /// - Parameter factor: The factor.
    /// - Returns: The bits.
    private static func destinationBits(_ factor: BlendFactor) -> UInt32 {
        switch factor {
        case .zero: 0x10
        case .one: 0x20
        case .sourceColour: 0x30
        case .oneMinusSourceColour: 0x40
        case .sourceAlpha: 0x50
        case .oneMinusSourceAlpha: 0x60
        case .destinationAlpha: 0x70
        case .oneMinusDestinationAlpha: 0x80
        case .destinationColour, .oneMinusDestinationColour, .sourceAlphaSaturated: 0
        }
    }

    /// Returns coordinates' number in `texCoordGen_t`, 0 for none.
    ///
    /// - Parameter coordinates: The coordinates.
    /// - Returns: The number.
    private static func coordinatesNumber(_ coordinates: TextureCoordinates?) -> Int {
        switch coordinates {
        case nil: 0
        case .lightmap: 2
        case .surface: 3
        case .environment: 4
        case .vectors: 6
        }
    }

    /// Returns a culling's number in `cullType_t`.
    ///
    /// - Parameter culling: Which faces are hidden.
    /// - Returns: The number.
    private static func cullNumber(_ culling: MaterialDefinition.Culling) -> Int {
        switch culling {
        case .back: 0
        case .front: 1
        case .none: 2
        }
    }

    /// Returns a combination's `multitextureEnv`: 0, `GL_MODULATE` or `GL_ADD`.
    ///
    /// - Parameter combine: The combination.
    /// - Returns: The number.
    private static func multitextureNumber(_ combine: MultitextureCombine?) -> Int {
        switch combine {
        case nil: 0
        case .modulate: 0x2100
        case .add: 0x0104
        }
    }

    /// Returns a fog pass's number in `fogPass_t`.
    ///
    /// - Parameter pass: The pass.
    /// - Returns: The number.
    private static func fogPassNumber(_ pass: FogPass) -> Int {
        switch pass {
        case .none: 0
        case .equal: 1
        case .lessOrEqual: 2
        }
    }

    /// Returns a fog adjustment's number in `acff_t`.
    ///
    /// - Parameter adjustment: The adjustment.
    /// - Returns: The number.
    private static func fogAdjustmentNumber(_ adjustment: FogAdjustment) -> Int {
        switch adjustment {
        case .none: 0
        case .modulateRGB: 1
        case .modulateRGBA: 2
        case .modulateAlpha: 3
        }
    }

    /// Returns the name `assets_shaders.c` gives a back-end path.
    ///
    /// - Parameter iterator: The path.
    /// - Returns: The name.
    private static func iteratorName(_ iterator: StageIterator) -> String {
        switch iterator {
        case .generic: "generic"
        case .sky: "sky"
        case .vertexLitTexture: "vertexlit"
        case .lightmappedMultitexture: "multitexture"
        }
    }
}
