// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The overbright bits and brightness tables made from the settings (`R_SetColorMappings`, `tr_image.c`).
///
/// Overbright bits let lightmaps brighten a surface past its texture's colours: the world is drawn at 1/2 or 1/4
/// brightness and the display's gamma ramp scales it back up. id uses them only full screen, with a gamma ramp,
/// and at most one bit on a 16-bit display. ``identityLight`` is the brightness that shows a texture as it is.
///
/// ``intensityTable`` brightens mipmapped textures as they are made. ``gammaTable`` is the display's ramp: the
/// final pass applies it, or, without one (``TextureSettings/deviceSupportsGamma`` clear), it is baked into
/// textures.
///
/// ```swift
/// let mappings = ColorMappings(settings: TextureSettings())
/// mappings.identityLightByte  // 127
/// ```
public struct ColorMappings: Equatable, Sendable {
    /// The overbright bits in use: 0, 1 or 2.
    public let overbrightBits: Int

    /// The brightness that leaves a texture as it is, `1 / 2^overbrightBits`.
    public let identityLight: Float

    /// ``identityLight`` as a byte: 255, 127 or 63.
    public let identityLightByte: UInt8

    /// The intensity used, which is never below 1; id writes it back to `r_intensity`.
    public let intensity: Float

    /// The gamma used, held between 0.5 and 3; id writes it back to `r_gamma`.
    public let gamma: Float

    /// The display's ramp: each byte raised to `1 / gamma`, then shifted left by the overbright bits and held at
    /// 255.
    public let gammaTable: [UInt8]

    /// Each byte times ``intensity``, held at 255.
    public let intensityTable: [UInt8]

    /// Creates the mappings that settings give.
    ///
    /// - Parameter settings: The cvars and display facts.
    public init(settings: TextureSettings) {
        var bits = settings.overBrightBits
        if !settings.deviceSupportsGamma || !settings.isFullscreen { bits = 0 }
        bits = min(bits, settings.colorBits > 16 ? 2 : 1)
        overbrightBits = max(bits, 0)
        identityLight = 1 / Float(1 << overbrightBits)
        identityLightByte = UInt8(255 * identityLight)
        intensity = settings.intensity <= 1 ? 1 : settings.intensity
        gamma = settings.gamma < 0.5 ? 0.5 : settings.gamma > 3 ? 3 : settings.gamma
        gammaTable = (0..<256).map { [gamma, overbrightBits] index in
            // C promotes the float arguments to double for pow and adds the float 0.5 in double.
            let corrected = gamma == 1 ? index : Int(255 * pow(Double(Float(index) / 255), Double(1 / gamma)) + 0.5)
            return UInt8(min(max(corrected << overbrightBits, 0), 255))
        }
        intensityTable = (0..<256).map { [intensity] index in UInt8(min(Int(Float(index) * intensity), 255)) }
    }
}
