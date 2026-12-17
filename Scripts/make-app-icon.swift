#!/usr/bin/env swift
// SPDX-License-Identifier: GPL-2.0-or-later
// Makes the app icon's pictures from a logo the player has: `swift Scripts/make-app-icon.swift <logo>`.
//
// The pictures go into `App/Assets.xcassets/AppIcon.appiconset`, whose `Contents.json` names them; git ignores them: the Quake III logo is id
// Software's trademark and is never committed. Without them the app builds with the system's generic icon.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The side of the largest picture, in pixels.
let canvasSide = 1024

/// The rounded square the logo sits on, inside the canvas: Apple's macOS icon grid, an 824-pixel body with a
/// 100-pixel margin.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

/// The radius of the square's corners, in pixels.
let cornerRadius: CGFloat = 185

/// The most the logo may take of the canvas in either direction, in pixels.
let logoSide: CGFloat = 700

/// The sizes of the icon set's pictures, in points, each drawn at one and two pixels a point.
let pointSizes = [16, 32, 128, 256, 512]

/// The folder the pictures and their `Contents.json` go into, relative to the repository.
let iconSetPath = "App/Assets.xcassets/AppIcon.appiconset"

/// Returns the icon drawn at `side` pixels square: `logo` centred on a dark rounded square.
///
/// The logo's black background is drawn with a lighten blend, so it disappears into the square and only the
/// mark shows.
///
/// - Parameters:
///   - logo: The logo, any size, on a black background.
///   - side: The picture's width and height, in pixels.
/// - Returns: The picture, or `nil` when Core Graphics can't make it.
func drawIcon(_ logo: CGImage, side: Int) -> CGImage? {
    guard
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let gradient = CGGradient(
            colorsSpace: space,
            colors: [
                CGColor(red: 0.13, green: 0.13, blue: 0.14, alpha: 1),
                CGColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1),
            ] as CFArray,
            locations: [0, 1])
    else { return nil }
    let scale = CGFloat(side) / CGFloat(canvasSide)
    context.interpolationQuality = .high
    context.scaleBy(x: scale, y: scale)
    context.addPath(CGPath(roundedRect: body, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
    context.clip()
    context.drawLinearGradient(
        gradient, start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
    context.setBlendMode(.lighten)
    let fit = min(logoSide / CGFloat(logo.width), logoSide / CGFloat(logo.height))
    let size = CGSize(width: CGFloat(logo.width) * fit, height: CGFloat(logo.height) * fit)
    let centre = CGFloat(canvasSide) / 2
    let origin = CGPoint(x: centre - size.width / 2, y: centre - size.height / 2)
    context.draw(logo, in: CGRect(origin: origin, size: size))
    return context.makeImage()
}

/// Writes `image` as a PNG file at `path`.
///
/// - Parameters:
///   - image: The picture.
///   - path: Where to write it.
/// - Returns: Whether the file was written.
func writePNG(_ image: CGImage, to path: String) -> Bool {
    guard
        let destination = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
}

/// Reads the first picture of the image file at `path`, in any format ImageIO reads (PNG, JPEG, WebP and more).
///
/// - Parameter path: The file.
/// - Returns: The picture, or `nil` when the file can't be read.
func readImage(at path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

guard CommandLine.arguments.count == 2, let logo = readImage(at: CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: swift Scripts/make-app-icon.swift <logo image>\n".utf8))
    exit(1)
}
var written = 0
for points in pointSizes {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        guard let picture = drawIcon(logo, side: points * scale), writePNG(picture, to: "\(iconSetPath)/\(name)")
        else {
            FileHandle.standardError.write(Data("could not make \(name)\n".utf8))
            exit(1)
        }
        written += 1
    }
}
print("Wrote \(written) pictures to \(iconSetPath); build the app to use them.")
