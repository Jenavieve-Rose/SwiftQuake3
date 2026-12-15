// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// One texture modifier packed for the stage kernel (`texModInfo_t`, `tr_local.h`).
///
/// The Swift mirror of `StageModifier` in `Shaders/ShaderTypes.h`: 32 bytes, with ``values`` at 0,
/// ``translation`` at 16, ``kind`` at 24 and ``function`` at 28. What ``values`` holds depends on ``kind``:
/// - 1, turbulence: the wave's base, amplitude, phase and frequency.
/// - 2, scale: the scales of *s* and *t* in *x* and *y*.
/// - 3, scroll: the speeds of *s* and *t*, in images a second.
/// - 4, stretch: the wave's base, amplitude, phase and frequency, with ``function`` its table.
/// - 5, transform: the matrix's m00, m01, m10 and m11, with ``translation`` added.
/// - 6, rotate: the speed in degrees a second in *x*.
/// - 7, entity translate: nothing; the speed is the program's.
///
/// ```swift
/// let modifier = try StageModifier(.rotate(33), material: material)
/// ```
struct StageModifier: BitwiseCopyable, Equatable, Sendable {
    /// The modifier's numbers, by kind.
    var values: SIMD4<Float> = .zero

    /// What a transform adds to *s* and *t*.
    var translation: SIMD2<Float> = .zero

    /// What the modifier does, 1 to 7.
    var kind: UInt32 = 0

    /// The wave table a stretch reads: 0 sine to 4 inverse sawtooth.
    var function: UInt32 = 0

    /// Creates an empty modifier, which fills unused slots.
    init() {}

    /// Packs a modifier.
    ///
    /// - Parameters:
    ///   - modifier: The modifier; not `.none`.
    ///   - material: The material, for the name in an error.
    /// - Throws: `EngineError.drop` for a stretch whose wave has no table, as id's `TableForFunc` did.
    init(_ modifier: TextureModifier, material: Material) throws(EngineError) {
        switch modifier {
        case .none: break
        case .turbulence(let wave):
            kind = 1
            values = wave.packed
        case .scale(let scale):
            kind = 2
            values = SIMD4(lowHalf: scale, highHalf: .zero)
        case .scroll(let speed):
            kind = 3
            values = SIMD4(lowHalf: speed, highHalf: .zero)
        case .stretch(let wave):
            kind = 4
            values = wave.packed
            function = try wave.tableNumber(in: material)
        case .transform(let row0, let row1, let translation):
            kind = 5
            values = SIMD4(lowHalf: row0, highHalf: row1)
            self.translation = translation
        case .rotate(let speed):
            kind = 6
            values = SIMD4(speed, 0, 0, 0)
        case .entityTranslate: kind = 7
        }
    }
}

/// Where one texture's coordinates come from and how they move, packed for the stage kernel (`textureBundle_t`).
///
/// The Swift mirror of `StageBundle` in `Shaders/ShaderTypes.h`: 176 bytes, with ``vectorS`` at 0, ``vectorT`` at
/// 16, ``coordinates`` at 32, ``modifierCount`` at 36 and ``modifiers`` at 48.
///
/// ```swift
/// let bundle = try StageBundle(stage.bundle, material: material)
/// ```
struct StageBundle: BitwiseCopyable, Sendable {
    /// The most modifiers a bundle holds (`TR_MAX_TEXMODS`).
    static let maximumModifiers = 4

    /// The vector *s* is measured along, for `tcGen vector`; *w* unused.
    var vectorS: SIMD4<Float> = .zero

    /// The vector *t* is measured along.
    var vectorT: SIMD4<Float> = .zero

    /// Where the coordinates come from: 0 nowhere, 1 the surface, 2 the lightmap, 3 the two vectors, 4 an
    /// environment map.
    var coordinates: UInt32 = 0

    /// The number of modifiers applied, in order.
    var modifierCount: UInt32 = 0

    /// The modifiers; slots past ``modifierCount`` are empty.
    var modifiers = InlineArray<4, StageModifier>(repeating: StageModifier())

    /// Creates a bundle whose coordinates come from nowhere, which ends the kernel's work on coordinates.
    init() {}

    /// Packs a bundle: its source and its modifiers up to the first `.none`, where id's loop stopped.
    ///
    /// - Parameters:
    ///   - bundle: The bundle, or `nil` for none.
    ///   - material: The material, for the name in an error.
    /// - Throws: `EngineError.drop` for a stretch without a table, or more modifiers than the kernel holds.
    init(_ bundle: TextureBundle?, material: Material) throws(EngineError) {
        guard let bundle, let source = bundle.coordinates else { return }
        switch source {
        case .surface: coordinates = 1
        case .lightmap: coordinates = 2
        case .vectors(let s, let t):
            coordinates = 3
            vectorS = SIMD4(s, 0)
            vectorT = SIMD4(t, 0)
        case .environment: coordinates = 4
        }
        let used = bundle.modifiers.prefix { if case .none = $0 { false } else { true } }
        guard used.count <= Self.maximumModifiers else {
            throw EngineError.drop("ERROR: too many tcMod stages in shader '\(material.name)'\n")
        }
        for (index, modifier) in used.enumerated() {
            modifiers[index] = try StageModifier(modifier, material: material)
        }
        modifierCount = UInt32(used.count)
    }
}
