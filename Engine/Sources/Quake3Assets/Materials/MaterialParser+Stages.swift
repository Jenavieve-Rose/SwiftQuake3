// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What a stage's directives have set so far, with the parts that later ones can still use.
///
/// ``MaterialParser/parseStage()`` fills one in. Waves and colours stay even while another source is chosen, as
/// they do in id's structure.
struct StageDraft {
    /// The stage.
    var stage = MaterialStage()

    /// The image of `map` and `clampmap`, which is also the first of an animation.
    var firstImage: MaterialImage?

    /// The images of `animMap`.
    var animation: [MaterialImage] = []

    /// What the colour is multiplied by, or `nil` until a directive says.
    var colour: ColourSource?

    /// The wave of `rgbGen wave`.
    var colourWave = MaterialWave()

    /// The wave of `alphaGen wave`.
    var alphaWave = MaterialWave()

    /// The vectors of `tcGen vector`.
    var vectors = (s: Vector3.zero, t: Vector3.zero)

    /// A Boolean value that indicates whether `depthwrite` is given, after which blending doesn't turn it off.
    var isDepthExplicit = false

    /// Returns the stage as far as it was read, before the closing brace works out the rest.
    ///
    /// - Parameter missingImage: The image the stage named that couldn't be found, or `nil` if the stage stopped
    ///   for another reason.
    /// - Returns: The unfinished stage.
    func unfinished(missingImage: MaterialImage?) -> UnfinishedStage {
        var stage = stage
        stage.images = animation.isEmpty ? firstImage.map { [$0] } ?? [] : animation
        if let colour { stage.colour = colour }
        return UnfinishedStage(stage: stage, hasColour: colour != nil, missingImage: missingImage)
    }

    /// Returns the stage with everything filled in that the script leaves open (the end of `ParseStage`).
    ///
    /// - Returns: The stage.
    func finished() -> MaterialStage {
        var stage = stage
        stage.images = animation.isEmpty ? firstImage.map { [$0] } ?? [] : animation
        let usesLightRange = [nil, .one, .sourceAlpha].contains(stage.sourceBlend)
        stage.colour = colour ?? (usesLightRange ? .identityLighting : .identity)
        if stage.sourceBlend == .one, stage.destinationBlend == .zero {
            (stage.sourceBlend, stage.destinationBlend, stage.writesDepth) = (nil, nil, true)
        }
        // id means to test for a plain alpha here, but compares with another list's constant, and so hits the
        // entity's.
        if stage.alpha == .entity, [.identity, .lightingDiffuse].contains(stage.colour) { stage.alpha = .skip }
        return stage
    }
}

/// The directives inside a stage.
extension MaterialParser {
    /// Parses a stage, from behind its opening brace to its closing one (`ParseStage`).
    ///
    /// - Returns: The stage.
    /// - Throws: `UnusableMaterial` when an image is missing, a directive is unknown or the stage isn't closed.
    mutating func parseStage() throws(UnusableMaterial) -> MaterialStage {
        var draft = StageDraft()
        do throws(UnusableMaterial) {
            while true {
                guard let word = reader.nextOnAnyLine() else { throw unusable("WARNING: no matching '}' found") }
                if word.gameBytes.first == UInt8(ascii: "}") { return draft.finished() }
                try parseStageDirective(word, into: &draft)
            }
        } catch {
            definition.unfinishedStage = draft.unfinished(missingImage: missingImage)
            throw error
        }
    }

    /// Parses a directive of a stage.
    ///
    /// - Parameters:
    ///   - word: The directive's first word.
    ///   - draft: The stage so far.
    /// - Throws: `UnusableMaterial` when the directive is unknown or its mistake makes the material unusable.
    private mutating func parseStageDirective(
        _ word: String, into draft: inout StageDraft
    ) throws(UnusableMaterial) {
        switch word.lowercasedASCII {
        case "map": try parseMap(into: &draft)
        case "clampmap":
            let path = try parameter(of: "clampmap")
            draft.setFirstImage(try image(path, isClamped: true))
        case "animmap": try parseAnimation(into: &draft)
        case "videomap": draft.stage.videoName = try parameter(of: "videoMmap")
        case "alphafunc": parseAlphaTest(try parameter(of: "alphaFunc"), into: &draft.stage)
        case "depthfunc":
            let function = try parameter(of: "depthfunc")
            switch function.lowercasedASCII {
            case "lequal": draft.stage.requiresEqualDepth = false
            case "equal": draft.stage.requiresEqualDepth = true
            default: reader.warn("WARNING: unknown depthfunc '\(function)' in shader '\(name)'")
            }
        case "detail": draft.stage.isDetail = true
        case "blendfunc": parseBlend(into: &draft)
        case "rgbgen": parseColour(into: &draft)
        case "alphagen": parseAlpha(into: &draft)
        case "texgen", "tcgen": parseCoordinates(into: &draft)
        case "tcmod": try parseTextureModifier(into: &draft.stage.textureModifiers)
        case "depthwrite": (draft.stage.writesDepth, draft.isDepthExplicit) = (true, true)
        default: throw unusable("WARNING: unknown parameter '\(word)' in shader '\(name)'")
        }
    }

    /// Returns the value that a directive can't do without.
    ///
    /// - Parameter directive: The directive's name in id's warning.
    /// - Returns: The value.
    /// - Throws: `UnusableMaterial` when the line has no more words.
    private mutating func parameter(of directive: String) throws(UnusableMaterial) -> String {
        guard let word = reader.next() else {
            throw unusable("WARNING: missing parameter for '\(directive)' keyword in shader '\(name)'")
        }
        return word
    }

    /// Returns a file's image with the settings in force.
    ///
    /// - Parameters:
    ///   - path: The image's name.
    ///   - isClamped: `true` to repeat only the image's edge.
    /// - Returns: The image.
    /// - Throws: `UnusableMaterial` when it can't be loaded.
    private mutating func image(_ path: String, isClamped: Bool = false) throws(UnusableMaterial) -> MaterialImage {
        guard imageExists(path) else {
            missingImage = MaterialImage(
                .file(path), hasMipmaps: hasMipmaps, canBeReduced: canBeReduced, isClamped: isClamped)
            throw unusable("WARNING: R_FindImageFile could not find '\(path)' in shader '\(name)'")
        }
        return MaterialImage(
            .file(path), hasMipmaps: hasMipmaps, canBeReduced: canBeReduced, isClamped: isClamped)
    }

    /// Parses `map <image>`, where the image can be `$lightmap` or `$whiteimage`.
    ///
    /// - Parameter draft: The stage so far.
    /// - Throws: `UnusableMaterial` when the image is missing.
    private mutating func parseMap(into draft: inout StageDraft) throws(UnusableMaterial) {
        let path = try parameter(of: "map")
        switch path.lowercasedASCII {
        case "$whiteimage": draft.setFirstImage(MaterialImage(.white))
        case "$lightmap":
            draft.stage.usesLightmap = true
            draft.setFirstImage(MaterialImage(.lightmap))
        default: draft.setFirstImage(try image(path))
        }
    }

    /// Parses `animMap <images a second> <image> …`.
    ///
    /// Images after the eighth are ignored.
    ///
    /// - Parameter draft: The stage so far.
    /// - Throws: `UnusableMaterial` when the speed or an image is missing.
    private mutating func parseAnimation(into draft: inout StageDraft) throws(UnusableMaterial) {
        draft.stage.imagesPerSecond = try parameter(of: "animMmap").floatPrefix
        while let path = reader.next() {
            guard draft.animation.count < MaterialStage.maximumImageCount else { continue }
            draft.animation.append(try image(path))
        }
    }

    /// Sets a stage's alpha test (`NameToAFunc`).
    ///
    /// - Parameters:
    ///   - test: The test's name. An unknown one turns the test off.
    ///   - stage: The stage.
    private mutating func parseAlphaTest(_ test: String, into stage: inout MaterialStage) {
        switch test.lowercasedASCII {
        case "gt0": stage.alphaTest = .greaterThanZero
        case "lt128": stage.alphaTest = .lessThanHalf
        case "ge128": stage.alphaTest = .atLeastHalf
        default:
            stage.alphaTest = nil
            reader.warn("WARNING: invalid alphaFunc name '\(test)' in shader '\(name)'")
        }
    }

    /// Parses `blendfunc <source> <destination>`, or `blendfunc` with `add`, `filter` or `blend`.
    ///
    /// - Parameter draft: The stage so far.
    private mutating func parseBlend(into draft: inout StageDraft) {
        let missing = "WARNING: missing parm for blendFunc in shader '\(name)'"
        guard let source = reader.next() else { return reader.warn(missing) }
        switch source.lowercasedASCII {
        case "add": (draft.stage.sourceBlend, draft.stage.destinationBlend) = (.one, .one)
        case "filter": (draft.stage.sourceBlend, draft.stage.destinationBlend) = (.destinationColour, .zero)
        case "blend":
            (draft.stage.sourceBlend, draft.stage.destinationBlend) = (.sourceAlpha, .oneMinusSourceAlpha)
        default:
            draft.stage.sourceBlend = blendFactor(source, in: BlendFactor.sourceNames)
            guard let destination = reader.next() else { return reader.warn(missing) }
            draft.stage.destinationBlend = blendFactor(destination, in: BlendFactor.destinationNames)
        }
        if !draft.isDepthExplicit { draft.stage.writesDepth = false }
    }

    /// Returns the blend factor of a name (`NameToSrcBlendMode`, `NameToDstBlendMode`).
    ///
    /// - Parameters:
    ///   - word: The factor's name.
    ///   - names: The names that are allowed, in lower case.
    /// - Returns: The factor, which is ``BlendFactor/one``, with a warning, for an unknown name.
    private mutating func blendFactor(_ word: String, in names: [String: BlendFactor]) -> BlendFactor {
        if let factor = names[word.lowercasedASCII] { return factor }
        reader.warn("WARNING: unknown blend mode '\(word)' in shader '\(name)', substituting GL_ONE")
        return .one
    }
}

extension StageDraft {
    /// Sets the image of `map` or `clampmap`.
    ///
    /// - Parameter image: The image, which also replaces the first of an animation.
    fileprivate mutating func setFirstImage(_ image: MaterialImage) {
        firstImage = image
        if !animation.isEmpty { animation[0] = image }
    }
}

extension BlendFactor {
    /// The factors of the source by their names in scripts, in lower case.
    fileprivate static let sourceNames: [String: BlendFactor] = [
        "gl_one": .one, "gl_zero": .zero, "gl_dst_color": .destinationColour,
        "gl_one_minus_dst_color": .oneMinusDestinationColour, "gl_src_alpha": .sourceAlpha,
        "gl_one_minus_src_alpha": .oneMinusSourceAlpha, "gl_dst_alpha": .destinationAlpha,
        "gl_one_minus_dst_alpha": .oneMinusDestinationAlpha, "gl_src_alpha_saturate": .sourceAlphaSaturated,
    ]

    /// The factors of the destination by their names in scripts, in lower case.
    fileprivate static let destinationNames: [String: BlendFactor] = [
        "gl_one": .one, "gl_zero": .zero, "gl_src_alpha": .sourceAlpha,
        "gl_one_minus_src_alpha": .oneMinusSourceAlpha, "gl_dst_alpha": .destinationAlpha,
        "gl_one_minus_dst_alpha": .oneMinusDestinationAlpha, "gl_src_color": .sourceColour,
        "gl_one_minus_src_color": .oneMinusSourceColour,
    ]
}
