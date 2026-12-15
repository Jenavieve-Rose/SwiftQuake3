// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
public import Quake3Foundation

extension MaterialRegistry {
    /// Finds the material with a name made for a light, or makes it (`R_FindShader`, `tr_shader.c`).
    ///
    /// A material made earlier with the name and the light, or a default material with the name, is returned as
    /// it is. Otherwise the script with the name makes it; without one, an image with the name and `.tga` unless
    /// it has another extension makes an implicit material for the light; without that, a default material with
    /// no stages is made, so that the name isn't looked for again. A lightmap the map doesn't have becomes
    /// ``LightmapSelection/byVertex``. Every call that makes a material runs `FinishShader`.
    ///
    /// ```swift
    /// let handle = try registry.find("models/players/sarge/band", lightmap: .none, mipmapsRawImage: true)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The name, with or without an extension; an empty name gives ``defaultMaterial``.
    ///   - lightmap: The light the material is made for.
    ///   - mipmapsRawImage: `true` to mipmap, picmip and repeat an image without a script; `false` to clamp it.
    /// - Returns: The material's handle.
    /// - Throws: `EngineError.drop` when an image is damaged.
    public mutating func find(
        _ name: String, lightmap: LightmapSelection, mipmapsRawImage: Bool
    ) throws(EngineError) -> MaterialHandle {
        guard !name.isEmpty else { return defaultMaterial }
        var lightmap = lightmap
        if case .index(let index) = lightmap, index >= lightmaps.count { lightmap = .byVertex }
        let stripped = Self.stripped(name)
        let newestFirst = (byName[Self.key(stripped)] ?? []).reversed()
        if let found = newestFirst.first(where: {
            materials[$0.rawValue].lightmap == lightmap || materials[$0.rawValue].isDefault
        }) {
            return found
        }
        var draft = MaterialDraft(
            name: Self.bounded(stripped), lightmap: lightmap, handle: MaterialHandle(rawValue: materials.count))
        if let definition = library.definition(named: stripped) {
            try fill(&draft, from: definition)
            return add(draft)
        }
        let path = defaultingToTarga(Self.bounded(name))
        let image = try textures.find(
            path, isMipmapped: mipmapsRawImage, allowsPicmip: mipmapsRawImage, wrap: mipmapsRawImage ? .repeat : .clamp)
        notices += textures.takeNotices()
        if let image {
            fillImplicitStages(&draft, image: image)
        } else {
            notices.append(ConsoleNotice("Couldn't find image for shader \(name)\n", isForDevelopers: true))
            draft.material.isDefault = true
        }
        return add(draft)
    }

    /// Finds the material with a name made for a light, or makes an implicit one from a texture that exists
    /// already (`RE_RegisterShaderFromImage`, used for the glyphs of fonts).
    ///
    /// - Parameters:
    ///   - name: The material's name, used whole.
    ///   - lightmap: The light it is made for.
    ///   - texture: The texture.
    /// - Returns: The material's handle.
    public mutating func register(_ name: String, lightmap: LightmapSelection, texture: TextureHandle) -> MaterialHandle
    {
        let newestFirst = (byName[Self.key(name)] ?? []).reversed()
        if let found = newestFirst.first(where: {
            materials[$0.rawValue].lightmap == lightmap || materials[$0.rawValue].isDefault
        }) {
            return found
        }
        var draft = MaterialDraft(
            name: Self.bounded(name), lightmap: lightmap, handle: MaterialHandle(rawValue: materials.count))
        fillImplicitStages(&draft, image: texture)
        return add(draft)
    }

    /// Finishes a draft and keeps it, unless there are ``maximumCount`` materials already
    /// (`GeneratePermanentShader` and `SortNewShader`).
    ///
    /// - Parameter draft: The draft, whose handle is the next one.
    /// - Returns: The new material's handle, or ``defaultMaterial`` when there is no room.
    mutating func add(_ draft: MaterialDraft) -> MaterialHandle {
        var draft = draft
        draft.finish(settings: settings, notices: &notices)
        guard materials.count < Self.maximumCount else {
            notices.append(ConsoleNotice("WARNING: GeneratePermanentShader - MAX_SHADERS hit\n"))
            return defaultMaterial
        }
        var material = draft.material
        // The new material goes after every material that doesn't sort after it.
        let position = (sortedHandles.lastIndex { materials[$0.rawValue].sort <= material.sort } ?? -1) + 1
        for handle in sortedHandles[position...] { materials[handle.rawValue].sortedIndex += 1 }
        material.sortedIndex = position
        sortedHandles.insert(material.handle, at: position)
        for key in material.pipelineKeys where pipelineKeys.insert(key).inserted { pendingPipelineKeys.append(key) }
        materials.append(material)
        byName[Self.key(material.name), default: []].append(material.handle)
        return material.handle
    }

    /// Returns a stage that draws one texture lit by the scene's lights and writes depth.
    ///
    /// It is the default stage of `R_FindShader` before the material's light is chosen.
    ///
    /// - Parameter texture: The texture.
    /// - Returns: The stage.
    static func implicitStage(_ texture: TextureHandle) -> CompiledStage {
        var stage = CompiledStage()
        stage.bundle.textures = [texture]
        stage.writesDepth = true
        return stage
    }

    /// Gives a draft without a script the stages for its light (the end of `R_FindShader`).
    ///
    /// - Parameters:
    ///   - draft: The draft.
    ///   - image: The image's texture.
    private func fillImplicitStages(_ draft: inout MaterialDraft, image: TextureHandle) {
        var first = Self.implicitStage(image)
        var lightmapped: CompiledStage?
        switch draft.material.lightmap {
        case .none: first.colour = .lightingDiffuse
        case .byVertex: (first.colour, first.alpha) = (.exactVertex, .skip)
        case .twoDimensional:
            (first.colour, first.alpha, first.writesDepth, first.depthTest) = (.vertex, .vertex, false, .disabled)
            (first.sourceBlend, first.destinationBlend) = (.sourceAlpha, .oneMinusSourceAlpha)
        case .whiteImage:
            lightmapped = first
            first = Self.implicitStage(textures.builtIn.white)
            first.colour = .identityLighting
        case .index(let index):
            lightmapped = first
            first = Self.implicitStage(lightmaps[index])
            (first.bundle.isLightmap, first.colour) = (true, .identity)
        }
        draft.slots[0] = StageSlot(isActive: true, stage: first)
        if var second = lightmapped {
            (second.colour, second.writesDepth) = (.identity, false)
            (second.sourceBlend, second.destinationBlend) = (.destinationColour, .zero)
            draft.slots[1] = StageSlot(isActive: true, stage: second)
        }
    }

    /// Returns a path with `.tga` added when it has no extension, printing id's warning when that overflows a
    /// path buffer (`COM_DefaultExtension` and `Com_sprintf`, `q_shared.c`).
    ///
    /// - Parameter path: The path, shorter than a buffer.
    /// - Returns: The path, cut to fit.
    private mutating func defaultingToTarga(_ path: String) -> String {
        let completed = GamePath.adding(defaultExtension: ".tga", to: path)
        let length = completed.gameBytes.count
        guard length >= GamePath.maximumLength else { return completed }
        notices.append(ConsoleNotice("Com_sprintf: overflow of \(length) in \(GamePath.maximumLength)\n"))
        return Self.bounded(completed)
    }

    /// Returns a name cut to fit a path buffer with its terminating zero (`Q_strncpyz` into `MAX_QPATH`).
    ///
    /// - Parameter name: The name.
    /// - Returns: At most 63 bytes of it.
    static func bounded(_ name: String) -> String {
        String(gameBytes: name.gameBytes.prefix(GamePath.maximumLength - 1))
    }
}
