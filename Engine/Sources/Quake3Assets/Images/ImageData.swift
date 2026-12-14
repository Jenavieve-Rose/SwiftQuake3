// SPDX-License-Identifier: GPL-2.0-or-later

/// A decoded image: its size, and four bytes for each pixel.
///
/// Every image format decodes to one, so nothing after this point knows what kind of file a picture came from.
/// ``GameAssets/image(at:)`` makes them.
///
/// ```swift
/// let start = (row * image.width + column) * ImageData.bytesPerPixel
/// let red = image.pixels[start]
/// ```
public struct ImageData: Equatable, Sendable {
    /// The size of a pixel in bytes.
    public static let bytesPerPixel = 4

    /// The number of pixels in a row.
    public let width: Int

    /// The number of rows.
    public let height: Int

    /// The pixels as red, green, blue and alpha, in rows from the top.
    ///
    /// An alpha of 255 is opaque.
    public let pixels: [UInt8]
}
