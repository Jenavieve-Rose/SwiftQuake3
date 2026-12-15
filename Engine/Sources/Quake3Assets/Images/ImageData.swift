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

    /// Creates an image from its pixels.
    ///
    /// Decoders make images this way, and so does the renderer for images it draws itself (`R_CreateBuiltinImages`,
    /// `tr_image.c`).
    ///
    /// ```swift
    /// let white = ImageData(width: 1, height: 1, pixels: [255, 255, 255, 255])
    /// ```
    ///
    /// - Precondition: `pixels` holds `width * height *` ``bytesPerPixel`` bytes.
    /// - Parameters:
    ///   - width: The number of pixels in a row.
    ///   - height: The number of rows.
    ///   - pixels: The pixels as red, green, blue and alpha, in rows from the top.
    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height * Self.bytesPerPixel, "Image size doesn't match its pixels")
        self.width = width
        self.height = height
        self.pixels = pixels
    }
}
