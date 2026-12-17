// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets

extension MaterialPipelines {
    /// Returns Metal's factor for one of id's blend factors.
    ///
    /// - Parameter factor: The factor.
    /// - Returns: Metal's factor of the same meaning.
    static func factor(_ factor: BlendFactor) -> MTLBlendFactor {
        switch factor {
        case .zero: .zero
        case .one: .one
        case .sourceColour: .sourceColor
        case .oneMinusSourceColour: .oneMinusSourceColor
        case .destinationColour: .destinationColor
        case .oneMinusDestinationColour: .oneMinusDestinationColor
        case .sourceAlpha: .sourceAlpha
        case .oneMinusSourceAlpha: .oneMinusSourceAlpha
        case .destinationAlpha: .destinationAlpha
        case .oneMinusDestinationAlpha: .oneMinusDestinationAlpha
        case .sourceAlphaSaturated: .sourceAlphaSaturated
        }
    }

    /// Returns the value of `materialAlphaTest` in `Shaders/Material.metal` for an alpha test.
    ///
    /// - Parameter test: The test, or `nil` for none.
    /// - Returns: 0 for none, 1 for greater than 0, 2 for less than a half, 3 for at least a half.
    static func alphaTestNumber(_ test: AlphaTest?) -> Int {
        switch test {
        case nil: 0
        case .greaterThanZero: 1
        case .lessThanHalf: 2
        case .atLeastHalf: 3
        }
    }

    /// Returns the value of `materialMultitexture` in `Shaders/Material.metal` for a combination.
    ///
    /// - Parameter combine: The combination, or `nil` for one texture.
    /// - Returns: 0 for one texture, 1 to multiply, 2 to add.
    static func multitextureNumber(_ combine: MultitextureCombine?) -> Int {
        switch combine {
        case nil: 0
        case .modulate: 1
        case .add: 2
        }
    }
}
