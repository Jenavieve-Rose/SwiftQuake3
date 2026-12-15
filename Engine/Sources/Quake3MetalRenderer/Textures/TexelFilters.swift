// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// id's arithmetic on RGBA texels, ported from `tr_image.c` to give the same bytes.
///
/// Texels are 4 bytes each, rows top first. Like id's, the mipmap filters work in place: a level is written
/// over the start of the one it came from, and the bytes after it keep what they held. ``TextureUpload`` calls
/// these in `Upload32`'s order.
///
/// ```swift
/// var texels = image.pixels
/// TexelFilters.mipMap(&texels, width: 8, height: 8, isSimple: true)  // the first 4×4 texels are level 1
/// ```
enum TexelFilters {
    /// The widest picture ``resample(_:width:height:toWidth:toHeight:)`` makes.
    static let maximumResampleWidth = 2_048

    /// The tint of each mipmap level when `r_colorMipLevels` is set: red, green, blue and alpha (`mipBlendColors`).
    static let mipBlendColors: [[Int]] =
        [[0, 0, 0, 0]] + (1..<16).map { [[255, 0, 0, 128], [0, 255, 0, 128], [0, 0, 255, 128]][($0 - 1) % 3] }

    /// Returns a picture stretched or shrunk to another size (`ResampleTexture`).
    ///
    /// Each texel averages four: two columns a quarter and three quarters of the way across its span, in two rows
    /// likewise. It filters properly only down to half the size; `Upload32` uses mipmaps to go further.
    ///
    /// - Parameters:
    ///   - texels: The picture's texels.
    ///   - width: The picture's width in texels.
    ///   - height: The picture's height in texels.
    ///   - outWidth: The new width.
    ///   - outHeight: The new height.
    /// - Returns: The new texels.
    /// - Throws: `EngineError.drop` when `outWidth` is more than ``maximumResampleWidth``.
    static func resample(
        _ texels: [UInt8], width: Int, height: Int, toWidth outWidth: Int, toHeight outHeight: Int
    ) throws(EngineError) -> [UInt8] {
        guard outWidth <= maximumResampleWidth else { throw EngineError.drop("ResampleTexture: max width") }
        // id's counters are 32-bit and unsigned, with 16 bits of fraction.
        let step = UInt32(truncatingIfNeeded: width * 0x10000 / outWidth)
        func columns(startingAt start: UInt32) -> [Int] {
            var fraction = start
            return (0..<outWidth).map { _ in
                defer { fraction &+= step }
                return Int(fraction >> 16) * 4
            }
        }
        let first = columns(startingAt: step >> 2)
        let second = columns(startingAt: 3 * (step >> 2))
        var output = [UInt8](repeating: 0, count: outWidth * outHeight * 4)
        for row in 0..<outHeight {
            let top = width * 4 * Int((Double(row) + 0.25) * Double(height) / Double(outHeight))
            let bottom = width * 4 * Int((Double(row) + 0.75) * Double(height) / Double(outHeight))
            for column in 0..<outWidth {
                let target = (row * outWidth + column) * 4
                for channel in 0..<4 {
                    let sum =
                        Int(texels[top + first[column] + channel]) + Int(texels[top + second[column] + channel])
                        + Int(texels[bottom + first[column] + channel]) + Int(texels[bottom + second[column] + channel])
                    output[target + channel] = UInt8(sum >> 2)
                }
            }
        }
        return output
    }

    /// Halves a picture in each direction in place (`R_MipMap`).
    ///
    /// With `isSimple` each texel averages a 2×2 block, and a picture one texel high or wide averages pairs. A
    /// 1×1 picture is left alone. Otherwise ``mipMapSmoothly(_:width:height:)`` is used.
    ///
    /// - Parameters:
    ///   - texels: The texels, whose start becomes the smaller picture.
    ///   - width: The picture's width, a power of two.
    ///   - height: The picture's height, a power of two.
    ///   - isSimple: `r_simpleMipMaps`.
    static func mipMap(_ texels: inout [UInt8], width: Int, height: Int, isSimple: Bool) {
        guard isSimple else { return mipMapSmoothly(&texels, width: width, height: height) }
        guard width != 1 || height != 1 else { return }
        let row = width * 4
        let halfWidth = width >> 1
        let halfHeight = height >> 1
        if halfWidth == 0 || halfHeight == 0 {
            for texel in 0..<(halfWidth + halfHeight) {
                for channel in 0..<4 {
                    let source = texel * 8 + channel
                    texels[texel * 4 + channel] = UInt8((Int(texels[source]) + Int(texels[source + 4])) >> 1)
                }
            }
            return
        }
        for y in 0..<halfHeight {
            for x in 0..<halfWidth {
                for channel in 0..<4 {
                    let source = y * 2 * row + x * 8 + channel
                    let sum =
                        Int(texels[source]) + Int(texels[source + 4]) + Int(texels[source + row])
                        + Int(texels[source + row + 4])
                    texels[(y * halfWidth + x) * 4 + channel] = UInt8(sum >> 2)
                }
            }
        }
    }

    /// Halves a picture in each direction in place with id's 4×4 filter (`R_MipMap2`).
    ///
    /// Each texel weighs the 4×4 block around its 2×2 source by 1-2-2-1 in each direction, wrapping at the
    /// edges. A picture one texel wide or high has no texels after halving, so `R_MipMap2` changes nothing: the
    /// next level is the start of this one.
    ///
    /// - Parameters:
    ///   - texels: The texels, whose start becomes the smaller picture.
    ///   - width: The picture's width, a power of two.
    ///   - height: The picture's height, a power of two.
    static func mipMapSmoothly(_ texels: inout [UInt8], width: Int, height: Int) {
        let outWidth = width >> 1
        let outHeight = height >> 1
        let weights = [1, 2, 2, 1]
        var output = [UInt8](repeating: 0, count: outWidth * outHeight * 4)
        for y in 0..<outHeight {
            for x in 0..<outWidth {
                for channel in 0..<4 {
                    var total = 0
                    for (row, rowWeight) in weights.enumerated() {
                        let sourceRow = (y * 2 - 1 + row) & (height - 1)
                        for (column, columnWeight) in weights.enumerated() {
                            let sourceColumn = (x * 2 - 1 + column) & (width - 1)
                            let texel = texels[(sourceRow * width + sourceColumn) * 4 + channel]
                            total += rowWeight * columnWeight * Int(texel)
                        }
                    }
                    output[(y * outWidth + x) * 4 + channel] = UInt8(total / 36)
                }
            }
        }
        texels.replaceSubrange(0..<output.count, with: output)
    }

    /// Brightens or gamma-corrects the colours of the first texels in place (`R_LightScaleTexture`).
    ///
    /// A mipmapped texture (`onlyGamma` clear) goes through the intensity table, and through the gamma table too
    /// when the display has no ramp. Other textures go through the gamma table only when the display has no ramp.
    /// Alpha is never changed.
    ///
    /// - Parameters:
    ///   - texels: The texels.
    ///   - count: How many texels, from the start, to change.
    ///   - onlyGamma: `true` for a texture without mipmaps.
    ///   - mappings: The tables.
    ///   - deviceSupportsGamma: ``TextureSettings/deviceSupportsGamma``.
    static func lightScale(
        _ texels: inout [UInt8], count: Int, onlyGamma: Bool, mappings: ColorMappings, deviceSupportsGamma: Bool
    ) {
        let table: [UInt8]
        switch (onlyGamma, deviceSupportsGamma) {
        case (true, true): return
        case (true, false): table = mappings.gammaTable
        case (false, true): table = mappings.intensityTable
        case (false, false): table = mappings.intensityTable.map { mappings.gammaTable[Int($0)] }
        }
        for texel in 0..<count {
            for channel in 0..<3 { texels[texel * 4 + channel] = table[Int(texels[texel * 4 + channel])] }
        }
    }

    /// Blends a colour over the colours of the first texels in place (`R_BlendOverTexture`).
    ///
    /// id shifts by 9 rather than dividing by 255, so the result is about half as bright as a true blend.
    ///
    /// - Parameters:
    ///   - texels: The texels.
    ///   - count: How many texels, from the start, to change.
    ///   - blend: The colour and its weight, each 0 to 255, from ``mipBlendColors``.
    static func blendOver(_ texels: inout [UInt8], count: Int, blend: [Int]) {
        let inverseAlpha = 255 - blend[3]
        for texel in 0..<count {
            for channel in 0..<3 {
                let value = (Int(texels[texel * 4 + channel]) * inverseAlpha + blend[channel] * blend[3]) >> 9
                texels[texel * 4 + channel] = UInt8(truncatingIfNeeded: value)
            }
        }
    }
}
