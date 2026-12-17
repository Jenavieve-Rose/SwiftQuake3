// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3Foundation

extension MaterialRegistry {
    /// Fills a draft from its script, finding its images as id's parser did (`ParseShader` in `R_FindShader`).
    ///
    /// The parser in ``MaterialLibrary`` read the script already; here its images become textures, the sky's first
    /// and then each stage's, `$lightmap` becomes the draft's lightmap or white, and a film takes a scratch texture.
    /// An unusable script still gives its stages, the one it stopped in included, and makes a default material.
    /// The parser's warnings follow the textures' messages.
    ///
    /// - Parameters:
    ///   - draft: The draft.
    ///   - definition: The script.
    /// - Throws: `EngineError.drop` when an image is damaged.
    mutating func fill(_ draft: inout MaterialDraft, from definition: MaterialDefinition) throws(EngineError) {
        var material = draft.material
        material.sort = definition.sort
        material.culling = definition.culling
        material.hasPolygonOffset = definition.hasPolygonOffset
        material.surfaceFlags = definition.surfaceFlags
        material.contentFlags = definition.contentFlags
        material.portalRange = definition.portalRange
        material.clampTime = definition.clampTime
        material.isEntityMergeable = definition.isEntityMergeable
        material.deforms = definition.deforms
        material.fog = definition.fog
        material.sun = definition.sun
        material.isExplicit = definition.isUsable
        material.isDefault = !definition.isUsable
        if let sky = definition.sky {
            material.sky = SkyTextures(
                cloudHeight: sky.cloudHeight, outerBox: try textures(of: sky.outerBox),
                innerBox: try textures(of: sky.innerBox))
            draft.isSky = true
        }
        var slot = 0
        for stage in definition.stages {
            draft.slots[slot] = StageSlot(isActive: true, stage: try compiled(stage, lightmap: material.lightmap))
            slot += 1
        }
        if let unfinished = definition.unfinishedStage, slot < MaterialDraft.slotCount {
            var stage = try compiled(unfinished.stage, lightmap: material.lightmap)
            if !unfinished.hasColour { stage.colour = nil }
            // Blending, depth and alpha test come at the closing brace, which wasn't reached.
            (stage.sourceBlend, stage.destinationBlend, stage.alphaTest) = (nil, nil, nil)
            (stage.writesDepth, stage.depthTest) = (false, .lessOrEqual)
            draft.slots[slot] = StageSlot(isActive: true, stage: stage)
            if let missing = unfinished.missingImage { _ = try texture(of: missing) }
        }
        draft.material = material
        // id parsed the script when the material was found, so its warnings name the material as it was asked for.
        let written = Array("'\(definition.name)'".gameBytes)
        let asked = Array("'\(material.name)'".gameBytes)
        notices += definition.warnings.map {
            ConsoleNotice(Self.replacing(written, with: asked, in: $0.message) + "\n")
        }
    }

    /// Returns game text with every run of bytes equal to `target` replaced.
    ///
    /// ```swift
    /// MaterialRegistry.replacing(Array("'A'".gameBytes), with: Array("'a'".gameBytes), in: "in shader 'A'")
    /// // "in shader 'a'"
    /// ```
    ///
    /// - Parameters:
    ///   - target: The bytes to find; not empty.
    ///   - replacement: The bytes to put in their place.
    ///   - text: The text.
    /// - Returns: The text with each run replaced, searching on after each replacement.
    static func replacing(_ target: [UInt8], with replacement: [UInt8], in text: String) -> String {
        let bytes = Array(text.gameBytes)
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index...].starts(with: target) {
                result += replacement
                index += target.count
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return String(gameBytes: result)
    }

    /// Returns a parsed stage with its images found, as `ParseStage` left it.
    ///
    /// - Parameters:
    ///   - stage: The parsed stage.
    ///   - lightmap: The material's light, which `$lightmap` stands for.
    /// - Returns: The stage.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func compiled(
        _ stage: MaterialStage, lightmap: LightmapSelection
    ) throws(EngineError) -> CompiledStage {
        var compiled = CompiledStage()
        for image in stage.images {
            switch image.source {
            case .lightmap:
                if case .index(let index) = lightmap {
                    compiled.bundle.textures.append(lightmaps[index])
                } else {
                    compiled.bundle.textures.append(textures.builtIn.white)
                }
            default:
                if let texture = try texture(of: image) { compiled.bundle.textures.append(texture) }
            }
        }
        if let film = stage.videoName, let number = startCinematic(film),
            textures.builtIn.scratch.indices.contains(number)
        {
            if compiled.bundle.textures.isEmpty {
                compiled.bundle.textures = [textures.builtIn.scratch[number]]
            } else {
                compiled.bundle.textures[0] = textures.builtIn.scratch[number]
            }
            compiled.bundle.isVideo = true
        }
        compiled.bundle.imagesPerSecond = stage.imagesPerSecond
        compiled.bundle.isLightmap = stage.usesLightmap
        compiled.bundle.coordinates = stage.coordinates
        compiled.bundle.modifiers = stage.textureModifiers
        compiled.colour = stage.colour
        compiled.alpha = stage.alpha
        compiled.sourceBlend = stage.sourceBlend
        compiled.destinationBlend = stage.destinationBlend
        compiled.alphaTest = stage.alphaTest
        compiled.writesDepth = stage.writesDepth
        compiled.depthTest = stage.requiresEqualDepth ? .equal : .lessOrEqual
        compiled.isDetail = stage.isDetail
        return compiled
    }

    /// Returns the textures of a sky box's sides, the default texture for a side that wasn't found.
    ///
    /// - Parameter box: The box's images, six or none.
    /// - Returns: The textures.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func textures(of box: [MaterialImage]) throws(EngineError) -> [TextureHandle] {
        var handles: [TextureHandle] = []
        for side in box {
            handles.append(try texture(of: side) ?? textures.builtIn.defaultTexture)
        }
        return handles
    }

    /// Returns the texture of a script's image, finding it with the image's settings, or `nil`.
    ///
    /// - Parameter image: The image.
    /// - Returns: The texture, or `nil` for a lightmap or an image that isn't there.
    /// - Throws: `EngineError.drop` when an image is damaged.
    private mutating func texture(of image: MaterialImage) throws(EngineError) -> TextureHandle? {
        let path: String
        switch image.source {
        case .file(let file), .placeholder(let file): path = file
        case .white: return textures.builtIn.white
        case .lightmap: return nil
        }
        let handle = try textures.find(
            path, isMipmapped: image.hasMipmaps, allowsPicmip: image.canBeReduced,
            wrap: image.isClamped ? .clamp : .repeat)
        notices += textures.takeNotices()
        return handle
    }
}
