// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Assets

/// An image the renderer makes itself, with how id creates its texture (`R_CreateBuiltinImages`, `tr_image.c`).
///
/// ``all(identityLightByte:)`` lists them in id's order, which decides their handles: `*default` is always the
/// first texture.
///
/// ```swift
/// for builtIn in BuiltInImage.all(identityLightByte: mappings.identityLightByte) {
///     _ = try registry.create(builtIn.name, image: builtIn.image, isMipmapped: builtIn.isMipmapped,
///         allowsPicmip: builtIn.allowsPicmip, wrap: builtIn.wrap)
/// }
/// ```
public struct BuiltInImage: Sendable {
    /// The size of `*default`, `*scratch` and `*dlight` (`DEFAULT_SIZE`, `DLIGHT_SIZE`).
    static let defaultSize = 16

    /// The size of `*fog`: distance across, depth down (`FOG_S`, `FOG_T`).
    static let fogSize = (width: 256, height: 32)

    /// The number of `*scratch` images, which cinematics draw into.
    static let scratchCount = 32

    /// The name, starting with `*`.
    public let name: String

    /// The texels.
    public let image: ImageData

    /// A Boolean value that indicates whether the texture has mipmaps.
    public let isMipmapped: Bool

    /// A Boolean value that indicates whether `r_picmip` halves the texture.
    public let allowsPicmip: Bool

    /// What the texture does past its edges.
    public let wrap: TextureWrap

    /// Returns the built-in images in the order id creates them.
    ///
    /// - `*default`: a grey 16×16 box with a white border, for a missing image.
    /// - `*white`: 8×8 white, used instead of turning texturing off.
    /// - `*identityLight`: 8×8 at ``ColorMappings/identityLightByte``, for missing lightmaps.
    /// - 32 `*scratch`: 16×16 at the same brightness, for cinematics.
    /// - `*dlight`: a 16×16 blob that falls off with the inverse square, for dynamic lights.
    /// - `*fog`: white whose alpha rises with distance and depth (``FogTable``).
    ///
    /// - Parameter identityLightByte: ``ColorMappings/identityLightByte``.
    /// - Returns: The images.
    public static func all(identityLightByte: UInt8) -> [BuiltInImage] {
        let side = defaultSize
        let identity = [UInt8]([identityLightByte, identityLightByte, identityLightByte, 255])
        let grey = Array(repeatElement(identity, count: side * side).joined())
        return [
            BuiltInImage("*default", defaultBox(), isMipmapped: true, allowsPicmip: false, wrap: .repeat),
            BuiltInImage("*white", solid(255, side: 8), isMipmapped: false, allowsPicmip: false, wrap: .repeat),
            // id passes the 16×16 buffer with a size of 8×8, so the texture is its first 64 texels.
            BuiltInImage(
                "*identityLight", ImageData(width: 8, height: 8, pixels: Array(grey.prefix(8 * 8 * 4))),
                isMipmapped: false, allowsPicmip: false, wrap: .repeat),
        ]
            + (0..<scratchCount).map { _ in
                BuiltInImage(
                    "*scratch", ImageData(width: side, height: side, pixels: grey), isMipmapped: false,
                    allowsPicmip: true, wrap: .clamp)
            }
            + [
                BuiltInImage("*dlight", dynamicLight(), isMipmapped: false, allowsPicmip: false, wrap: .clamp),
                BuiltInImage("*fog", fog(), isMipmapped: false, allowsPicmip: false, wrap: .clamp),
            ]
    }

    /// Creates a built-in image.
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - image: The texels.
    ///   - isMipmapped: `true` for mipmaps.
    ///   - allowsPicmip: `true` to allow `r_picmip`.
    ///   - wrap: The edge behaviour.
    private init(_ name: String, _ image: ImageData, isMipmapped: Bool, allowsPicmip: Bool, wrap: TextureWrap) {
        self.name = name
        self.image = image
        self.isMipmapped = isMipmapped
        self.allowsPicmip = allowsPicmip
        self.wrap = wrap
    }

    /// Returns a square of one grey level, alpha included (`*white`).
    ///
    /// - Parameters:
    ///   - value: Every byte's value.
    ///   - side: The width and height.
    /// - Returns: The image.
    private static func solid(_ value: UInt8, side: Int) -> ImageData {
        ImageData(width: side, height: side, pixels: [UInt8](repeating: value, count: side * side * 4))
    }

    /// Returns `*default`: bytes of 32 with a border of 255 (`R_CreateDefaultImage`).
    ///
    /// - Returns: The image.
    private static func defaultBox() -> ImageData {
        let side = defaultSize
        var pixels = [UInt8](repeating: 32, count: side * side * 4)
        for x in 0..<side {
            for (column, row) in [(x, 0), (0, x), (x, side - 1), (side - 1, x)] {
                let first = (row * side + column) * 4
                pixels.replaceSubrange(first..<first + 4, with: [255, 255, 255, 255])
            }
        }
        return ImageData(width: side, height: side, pixels: pixels)
    }

    /// Returns `*dlight`: 4,000 over the squared distance from the centre, held at 255 and cut to 0 below 75
    /// (`R_CreateDlightImage`).
    ///
    /// - Returns: The image.
    private static func dynamicLight() -> ImageData {
        let side = defaultSize
        var pixels: [UInt8] = []
        let centre = Float(side / 2) - 0.5
        for y in 0..<side {
            for x in 0..<side {
                let distance = (centre - Float(x)) * (centre - Float(x)) + (centre - Float(y)) * (centre - Float(y))
                let brightness = Int(4_000 / distance)
                let value = UInt8(brightness > 255 ? 255 : brightness < 75 ? 0 : brightness)
                pixels += [value, value, value, 255]
            }
        }
        return ImageData(width: side, height: side, pixels: pixels)
    }

    /// Returns `*fog`: white, with alpha from ``FogTable/factor(s:t:)`` at each texel's centre
    /// (`R_CreateFogImage`).
    ///
    /// - Returns: The image.
    private static func fog() -> ImageData {
        let (width, height) = fogSize
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let density = FogTable.factor(
                    s: (Float(x) + 0.5) / Float(width), t: (Float(y) + 0.5) / Float(height))
                pixels += [255, 255, 255, UInt8(255 * density)]
            }
        }
        return ImageData(width: width, height: height, pixels: pixels)
    }
}

/// How thick fog is at a distance and depth (`R_InitFogTable`, `R_FogFactor`, `tr_image.c`).
///
/// The table holds the square root of 0 to 1 in 256 steps. `*fog` is made from it, and fog on translucent
/// surfaces reads it for each vertex.
///
/// ```swift
/// FogTable.factor(s: 0.5, t: 0.5)  // 1: thick fog
/// ```
public enum FogTable {
    /// The number of entries (`FOG_TABLE_SIZE`).
    public static let size = 256

    /// The density at each step: `(i / 255)^0.5`, computed in double and kept as float.
    public static let values: [Float] = (0..<size).map { Float(pow(Double(Float($0) / Float(size - 1)), 0.5)) }

    /// Returns the fog's density from 0 to 1.
    ///
    /// `s` is the distance into the fog, scaled so that 1/8 is fully dense; `t` is the depth below the fog's
    /// surface, where the outer 1/32 at each end has none and the rest scales the distance.
    ///
    /// - Parameters:
    ///   - s: The distance coordinate, 0 to 1.
    ///   - t: The depth coordinate, 0 to 1.
    /// - Returns: The density.
    public static func factor(s: Float, t: Float) -> Float {
        // id mixes double constants into float arithmetic; each step rounds where its C does.
        var s = Float(Double(s) - 1.0 / 512)
        guard s >= 0, Double(t) >= 1.0 / 32 else { return 0 }
        if Double(t) < 31.0 / 32 { s *= (t - 1 / 32) / (30 / 32) }
        s *= 8
        if s > 1 { s = 1 }
        return values[Int(s * Float(size - 1))]
    }
}
