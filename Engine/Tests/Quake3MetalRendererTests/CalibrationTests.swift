// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing
import simd

@testable import Quake3MetalRenderer

/// Test T9.1: the calibration scene's silhouettes and object identifiers match where Quake's rules put them.
///
/// Every scene is 64 × 64 pixels with a 90° field of view both ways, so a point (*x*, *y*, *z*) seen by a viewer
/// at the origin facing +X lands at column 32 − 32·*y*/*x* and row 32 − 32·*z*/*x*. The expected identifiers
/// are filled in from that rule by hand, never from ``Calibration``.
@Suite("Calibration", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct CalibrationTests {
    /// The calibration image: red and green in its top row, blue and white in its bottom row.
    private static let image = ImageData(
        width: 2, height: 2,
        pixels: [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255])

    /// Makes a 64 × 64 calibration scene on a new renderer.
    ///
    /// - Returns: The scene.
    /// - Throws: `EngineError` when the setup fails.
    private func makeScene() throws -> CalibrationScene {
        let device = try #require(GPUSupport.device)
        let surface = try OffscreenSurface(device: device, size: PixelSize(width: 1, height: 1))
        let renderer = try MetalRenderer(device: device, surface: surface)
        return try CalibrationScene(renderer: renderer, size: PixelSize(width: 64, height: 64), image: Self.image)
    }

    /// Draws `objects` as seen by a viewer at the origin facing +X, with a 90° view over the whole target.
    ///
    /// - Parameters:
    ///   - scene: The scene to draw in.
    ///   - objects: The objects, first to last.
    /// - Returns: What they cover.
    /// - Throws: `EngineError` when the render fails.
    private func renderFromOrigin(_ scene: CalibrationScene, _ objects: [CalibrationObject]) throws
        -> CalibrationPicture
    {
        let clip =
            Calibration.projectionMatrix(fieldOfViewX: 90, fieldOfViewY: 90, zNear: 4, zFar: 1_000)
            * Calibration.viewMatrix(origin: .zero, axis: .identity)
        return try scene.render(
            objects, clipFromObject: clip, viewport: Calibration.viewport(x: 0, y: 0, width: 64, height: 64))
    }

    @Test("Axes, depth and culling put every object where Quake's rules say")
    func axesDepthAndCulling() throws {
        let picture = try renderFromOrigin(
            try makeScene(),
            [
                wall(id: 1, x: 100, left: 50, right: 0, top: 50, bottom: 0),
                wall(id: 3, x: 200, left: 200, right: 0, top: 200, bottom: 0),
                wall(id: 2, x: 200, left: 0, right: -100, top: -50, bottom: -100),
                wall(id: 4, x: 100, left: 0, right: -50, top: 50, bottom: 0, facesViewer: false),
                wall(id: 5, x: 100, left: 0, right: -50, top: 0, bottom: -25, facesViewer: false, culling: .front),
                wall(id: 6, x: 100, left: 100, right: 50, top: -25, bottom: -50, facesViewer: false, culling: .none),
                wall(id: 8, x: 5, left: -2.5, right: -5, top: -2.5, bottom: -5),
            ])
        var expected = Silhouettes(width: 64, height: 64)
        expected.fill(3, columns: 0..<32, rows: 0..<32)  // Far, up and to the left.
        expected.fill(1, columns: 16..<32, rows: 16..<32)  // Nearer, so in front of 3 though drawn first.
        expected.fill(2, columns: 32..<48, rows: 40..<48)  // Down and to the right.
        // 4 shows its back with back culling: nothing.
        expected.fill(5, columns: 32..<48, rows: 32..<40)  // Its back, with front culling.
        expected.fill(6, columns: 0..<16, rows: 40..<48)  // Its back, two-sided.
        expected.fill(8, columns: 48..<64, rows: 48..<64)  // Just past the near plane, where depth is near 0.
        #expect(picture.objectIDs == expected.identifiers)
    }

    @Test("Texture coordinate (0, 0) is the top-left texel of the image")
    func textureOrigin() throws {
        let picture = try renderFromOrigin(
            try makeScene(), [wall(id: 1, x: 100, left: 50, right: -50, top: 50, bottom: -50)])
        #expect(picture.colour(x: 20, y: 20) == SIMD4(255, 0, 0, 255))
        #expect(picture.colour(x: 43, y: 20) == SIMD4(0, 255, 0, 255))
        #expect(picture.colour(x: 20, y: 43) == SIMD4(0, 0, 255, 255))
        #expect(picture.colour(x: 43, y: 43) == SIMD4(255, 255, 255, 255))
    }

    @Test("The weapon's depth range puts it in front of nearer walls")
    func weaponDepthRange() throws {
        let scene = try makeScene()
        let wall = wall(id: 1, x: 100, left: 50, right: 0, top: 50, bottom: 0)
        var weapon = self.wall(id: 7, x: 300, left: 75, right: 0, top: 75, bottom: 0)
        let behind = try renderFromOrigin(scene, [wall, weapon])
        weapon.depthRange = .weapon
        let inFront = try renderFromOrigin(scene, [wall, weapon])
        var expected = Silhouettes(width: 64, height: 64)
        expected.fill(1, columns: 16..<32, rows: 16..<32)
        #expect(behind.objectIDs == expected.identifiers)
        expected.fill(7, columns: 24..<32, rows: 24..<32)
        #expect(inFront.objectIDs == expected.identifiers)
    }

    @Test("The 2D layer has its origin at the top-left corner and y growing down")
    func screenOrigin() throws {
        let scene = try makeScene()
        let objects = [
            screenRectangle(id: 1, left: 0, top: 0, right: 16, bottom: 8),
            screenRectangle(id: 2, left: 40, top: 50, right: 64, bottom: 64),
        ]
        let picture = try scene.render(
            objects, clipFromObject: Calibration.screenMatrix(width: 64, height: 64),
            viewport: Calibration.viewport(x: 0, y: 0, width: 64, height: 64))
        var expected = Silhouettes(width: 64, height: 64)
        expected.fill(1, columns: 0..<16, rows: 0..<8)
        expected.fill(2, columns: 40..<64, rows: 50..<64)
        #expect(picture.objectIDs == expected.identifiers)
        #expect(picture.colour(x: 1, y: 1) == SIMD4(255, 0, 0, 255))
        #expect(picture.colour(x: 62, y: 62) == SIMD4(255, 255, 255, 255))
    }

    @Test("A turned viewer in a view placed from the top-left sees the world from its own axes")
    func turnedViewerAndViewport() throws {
        // Facing +Y, so +X is to the right; the view is 32 × 32 pixels at (8, 4), its centre at (24, 20).
        let origin = Vector3(10, 20, 30)
        let axis = Axis(Angles(pitch: 0, yaw: 90, roll: 0))
        let clip =
            Calibration.projectionMatrix(fieldOfViewX: 90, fieldOfViewY: 90, zNear: 4, zFar: 1_000)
            * Calibration.viewMatrix(origin: origin, axis: axis)
        let near = CalibrationObject.quad(
            id: 1, topLeft: origin + Vector3(0, 100, 50), topRight: origin + Vector3(50, 100, 50),
            bottomRight: origin + Vector3(50, 100, 0), bottomLeft: origin + Vector3(0, 100, 0))
        let background = CalibrationObject.quad(
            id: 2, topLeft: origin + Vector3(-500, 200, 500), topRight: origin + Vector3(500, 200, 500),
            bottomRight: origin + Vector3(500, 200, -500), bottomLeft: origin + Vector3(-500, 200, -500))
        let picture = try makeScene().render(
            [near, background], clipFromObject: clip,
            viewport: Calibration.viewport(x: 8, y: 4, width: 32, height: 32))
        var expected = Silhouettes(width: 64, height: 64)
        expected.fill(2, columns: 8..<40, rows: 4..<36)
        expected.fill(1, columns: 24..<32, rows: 12..<20)
        #expect(picture.objectIDs == expected.identifiers)
    }

    @Test("The Swift mirrors of the calibration structures match the shader's layout")
    func structureLayout() throws {
        let layout = try makeScene().shaderLayout()
        let swift: [Int?] = [
            MemoryLayout<CalibrationVertex>.size, MemoryLayout<CalibrationVertex>.alignment,
            MemoryLayout<CalibrationVertex>.offset(of: \.position),
            MemoryLayout<CalibrationVertex>.offset(of: \.textureCoordinate),
            MemoryLayout<CalibrationVertex>.offset(of: \.objectID),
            MemoryLayout<CalibrationVertex>.offset(of: \.padding),
            MemoryLayout<CalibrationUniforms>.size, MemoryLayout<CalibrationUniforms>.alignment,
            MemoryLayout<CalibrationUniforms>.offset(of: \.clipFromObject),
        ]
        #expect(layout == swift.map { $0 ?? -1 })
    }

    /// Returns an upright wall at distance `x` in front of a viewer at the origin facing +X.
    ///
    /// - Parameters:
    ///   - id: The wall's number.
    ///   - x: Its distance along +X.
    ///   - left: Its left edge as seen from the origin: the larger *y*.
    ///   - right: Its right edge: the smaller *y*.
    ///   - top: Its top edge, in *z*.
    ///   - bottom: Its bottom edge, in *z*.
    ///   - facesViewer: Whether its front faces the origin; otherwise its back does.
    ///   - culling: The side it leaves out.
    /// - Returns: The wall, textured with (0, 0) at its top-left corner as seen from the origin.
    private func wall(
        id: UInt32, x: Float, left: Float, right: Float, top: Float, bottom: Float, facesViewer: Bool = true,
        culling: MaterialDefinition.Culling = .back
    ) -> CalibrationObject {
        let topLeft = Vector3(x, left, top)
        let topRight = Vector3(x, right, top)
        let bottomRight = Vector3(x, right, bottom)
        let bottomLeft = Vector3(x, left, bottom)
        return facesViewer
            ? .quad(
                id: id, topLeft: topLeft, topRight: topRight, bottomRight: bottomRight, bottomLeft: bottomLeft,
                culling: culling)
            : .quad(
                id: id, topLeft: topLeft, topRight: bottomLeft, bottomRight: bottomRight, bottomLeft: topRight,
                culling: culling)
    }

    /// Returns a two-sided rectangle on the 2D layer, as id draws 2D pictures (`RB_SetGL2D`, `tr_backend.c`).
    ///
    /// - Parameters:
    ///   - id: The rectangle's number.
    ///   - left: Its left edge in pixels.
    ///   - top: Its top edge in pixels, from the top of the screen.
    ///   - right: Its right edge in pixels.
    ///   - bottom: Its bottom edge in pixels.
    /// - Returns: The rectangle.
    private func screenRectangle(id: UInt32, left: Float, top: Float, right: Float, bottom: Float)
        -> CalibrationObject
    {
        .quad(
            id: id, topLeft: Vector3(left, top, 0), topRight: Vector3(right, top, 0),
            bottomRight: Vector3(right, bottom, 0), bottomLeft: Vector3(left, bottom, 0), culling: .none)
    }
}

/// The object number expected at every pixel of a calibration picture, painted by hand.
///
/// ```swift
/// var expected = Silhouettes(width: 64, height: 64)
/// expected.fill(1, columns: 16..<32, rows: 16..<32)
/// #expect(picture.objectIDs == expected.identifiers)
/// ```
private struct Silhouettes {
    /// The width in pixels.
    let width: Int

    /// The object numbers, rows from the top; 0 where no object is expected.
    private(set) var identifiers: [UInt32]

    /// Creates an empty picture.
    ///
    /// - Parameters:
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    init(width: Int, height: Int) {
        self.width = width
        identifiers = Array(repeating: 0, count: width * height)
    }

    /// Paints a rectangle of pixels with an object's number, over what is there.
    ///
    /// - Parameters:
    ///   - id: The object's number.
    ///   - columns: The columns, from the left.
    ///   - rows: The rows, from the top.
    mutating func fill(_ id: UInt32, columns: Range<Int>, rows: Range<Int>) {
        for row in rows {
            for column in columns {
                identifiers[row * width + column] = id
            }
        }
    }
}
