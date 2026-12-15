// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets

/// A pair of blends two stages can be drawn with in one pass, and what the pass becomes (`collapse_t`).
private struct CollapseRule {
    /// The first stage's blend, `nil` for none.
    let first: Blend?

    /// The second stage's blend.
    let second: Blend

    /// How the second texture combines with the first.
    let combine: MultitextureCombine

    /// The blend of the stage that results, `nil` for none.
    let result: Blend?
}

/// A stage's source and destination factors.
private struct Blend: Equatable {
    /// The source factor.
    let source: BlendFactor

    /// The destination factor.
    let destination: BlendFactor

    /// The filter written `GL_DST_COLOR GL_ZERO`.
    static let filter = Blend(source: .destinationColour, destination: .zero)

    /// The filter written `GL_ZERO GL_SRC_COLOR`.
    static let reverseFilter = Blend(source: .zero, destination: .sourceColour)

    /// Adding, `GL_ONE GL_ONE`.
    static let add = Blend(source: .one, destination: .one)
}

extension MaterialDraft {
    /// The pairs `CollapseMultitexture` folds, in the order it tries them (`collapse[]`, `tr_shader.c`).
    private static let collapseRules: [CollapseRule] = [
        CollapseRule(first: nil, second: .reverseFilter, combine: .modulate, result: nil),
        CollapseRule(first: nil, second: .filter, combine: .modulate, result: nil),
        CollapseRule(first: .filter, second: .filter, combine: .modulate, result: .filter),
        CollapseRule(first: .reverseFilter, second: .filter, combine: .modulate, result: .filter),
        CollapseRule(first: .filter, second: .reverseFilter, combine: .modulate, result: .filter),
        CollapseRule(first: .reverseFilter, second: .reverseFilter, combine: .modulate, result: .filter),
        CollapseRule(first: nil, second: .add, combine: .add, result: nil),
        CollapseRule(first: .add, second: .add, combine: .add, result: .add),
    ]

    /// Folds the first two stages into one that samples two textures, when they allow it; returns `true` if it did
    /// (`CollapseMultitexture`, `tr_shader.c`).
    ///
    /// The stages must differ only in their blends, which must be a pair in ``collapseRules``, and have colours and
    /// alphas of the same kinds. Like id, only the colours' waves are compared beyond their kinds, so two constant
    /// colours or two alpha waves fold whatever their values. The later stages move down one slot.
    ///
    /// - Returns: `true` when the stages were folded; otherwise, `false`.
    mutating func collapseMultitexture() -> Bool {
        guard slots[0].isActive, slots[1].isActive else { return false }
        let (first, second) = (slots[0].stage, slots[1].stage)
        guard first.depthTest == second.depthTest, first.alphaTest == second.alphaTest else { return false }
        let firstBlend = Self.blend(of: first)
        guard let secondBlend = Self.blend(of: second),
            let rule = Self.collapseRules.first(where: { $0.first == firstBlend && $0.second == secondBlend }),
            first.blends == (firstBlend != nil),
            first.colour?.idNumber == second.colour?.idNumber, first.alpha.idNumber == second.alpha.idNumber
        else { return false }
        if rule.combine == .add, first.colour != .identity { return false }
        if case .wave(let wave) = first.colour, case .wave(let other) = second.colour, !wave.isBitwiseEqual(to: other) {
            return false
        }
        // id compares the alpha waves only when alphaGen is CGEN_WAVEFORM's number, which is AGEN_PORTAL, whose
        // waves are never set; alpha waves fold unchecked.
        var folded = first
        if first.bundle.isLightmap {
            folded.bundle = second.bundle
            folded.secondBundle = first.bundle
        } else {
            folded.secondBundle = second.bundle
        }
        folded.sourceBlend = rule.result?.source
        folded.destinationBlend = rule.result?.destination
        material.multitexture = rule.combine
        slots[0].stage = folded
        for slot in 1..<(Self.slotCount - 1) { slots[slot] = slots[slot + 1] }
        slots[Self.slotCount - 1] = .empty
        return true
    }

    /// Cuts the material to one stage lit by vertices (`VertexLightingCollapse`, `tr_shader.c`).
    ///
    /// An opaque material keeps the texture of its best stage: lightmaps, made coordinates, modifiers and colours
    /// other than plain ones count against a stage, and the first of the best wins. Others keep their first stage,
    /// or the second when the first is a lightmap, with colours that only work in pairs made plain.
    mutating func collapseForVertexLighting() {
        if material.sort == MaterialSort.opaque {
            var best = 0
            var bestRank = -999_999
            for slot in 0..<Self.slotCount {
                guard slots[slot].isActive else { break }
                let stage = slots[slot].stage
                var rank = 0
                if stage.bundle.isLightmap { rank -= 100 }
                if stage.bundle.coordinates != .surface { rank -= 5 }
                if !stage.bundle.modifiers.isEmpty { rank -= 5 }
                if stage.colour != .identity, stage.colour != .identityLighting { rank -= 3 }
                if rank > bestRank { (best, bestRank) = (slot, rank) }
            }
            slots[0].stage.bundle = slots[best].stage.bundle
            slots[0].stage.sourceBlend = nil
            slots[0].stage.destinationBlend = nil
            slots[0].stage.writesDepth = true
            slots[0].stage.colour = material.lightmap == .none ? .lightingDiffuse : .exactVertex
            slots[0].stage.alpha = .skip
        } else {
            // Not a lightmap, as on tesla coils.
            if slots[0].stage.bundle.isLightmap { slots[0] = slots[1] }
            let (first, second) = (slots[0].stage.colour, slots[1].stage.colour)
            if first == .oneMinusEntity || second == .oneMinusEntity { slots[0].stage.colour = .identityLighting }
            if Self.isCrossFade(first, second) || Self.isCrossFade(second, first) {
                slots[0].stage.colour = .identityLighting
            }
        }
        for slot in 1..<Self.slotCount {
            guard slots[slot].isActive else { break }
            slots[slot] = .empty
        }
    }

    /// Returns `true` if `rising` is a sawtooth wave and `falling` an inverse one, a cross-fade that a single
    /// stage can't draw; otherwise, `false`.
    ///
    /// - Parameters:
    ///   - rising: The first stage's colour.
    ///   - falling: The second stage's colour.
    /// - Returns: `true` for a cross-fade.
    private static func isCrossFade(_ rising: ColourSource?, _ falling: ColourSource?) -> Bool {
        guard case .wave(let up) = rising, case .wave(let down) = falling else { return false }
        return up.function == .sawtooth && down.function == .inverseSawtooth
    }

    /// Returns a stage's blend as a pair, or `nil` when it doesn't blend or has only one factor.
    ///
    /// - Parameter stage: The stage.
    /// - Returns: The pair.
    private static func blend(of stage: CompiledStage) -> Blend? {
        guard let source = stage.sourceBlend, let destination = stage.destinationBlend else { return nil }
        return Blend(source: source, destination: destination)
    }
}

extension MaterialWave {
    /// Returns `true` if the two waves have the same function and the same bits in every number, as `memcmp`
    /// compares them; otherwise, `false`.
    ///
    /// - Parameter other: The other wave.
    /// - Returns: `true` when they are the same bit for bit.
    func isBitwiseEqual(to other: MaterialWave) -> Bool {
        function == other.function && base.bitPattern == other.base.bitPattern
            && amplitude.bitPattern == other.amplitude.bitPattern && phase.bitPattern == other.phase.bitPattern
            && frequency.bitPattern == other.frequency.bitPattern
    }
}
