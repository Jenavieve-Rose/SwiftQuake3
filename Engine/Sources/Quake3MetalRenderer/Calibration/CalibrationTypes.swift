// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import simd

/// One corner of a calibration object, laid out as `CalibrationVertex` in `Shaders/Calibration.metal`.
///
/// ``CalibrationObject`` makes them; ``CalibrationScene`` copies them into its vertex buffer. The layout is
/// 32 bytes: the position at 0, the texture coordinate at 16, the object's number at 24 and padding at 28. A
/// test compares it with the shader's own report (`calibrationLayout`).
///
/// ```swift
/// let corner = CalibrationVertex(position: Vector3(100, 0, 0), textureCoordinate: SIMD2(0, 1), objectID: 1)
/// ```
struct CalibrationVertex: Equatable, BitwiseCopyable {
    /// The corner's position, with *w* set to 1: world units in the 3D scene, pixels in the 2D one.
    var position: SIMD4<Float>

    /// The texture coordinate: *s* across, *t* down; (0, 0) is the first texel of the image's top row.
    var textureCoordinate: SIMD2<Float>

    /// The number of the object the corner belongs to; 0 is left for pixels no object covers.
    var objectID: UInt32

    /// Unused; keeps the structure the shader's size.
    var padding: UInt32 = 0

    /// Creates a corner.
    ///
    /// - Parameters:
    ///   - position: The corner's position.
    ///   - textureCoordinate: Its texture coordinate.
    ///   - objectID: Its object's number, at least 1.
    init(position: Vector3, textureCoordinate: SIMD2<Float>, objectID: UInt32) {
        self.position = SIMD4(position, 1)
        self.textureCoordinate = textureCoordinate
        self.objectID = objectID
    }
}

/// What every corner of a calibration draw shares, laid out as `CalibrationUniforms` in
/// `Shaders/Calibration.metal`.
///
/// One matrix, 64 bytes at offset 0, 16-byte aligned.
///
/// ```swift
/// let uniforms = CalibrationUniforms(clipFromObject: Calibration.screenMatrix(width: 64, height: 64))
/// ```
struct CalibrationUniforms: BitwiseCopyable {
    /// The matrix from the corners' space to clip space.
    var clipFromObject: simd_float4x4
}

/// A flat shape in the calibration scene, with its number, the side it is seen from and its depth range.
///
/// Tests build scenes from quadrilaterals placed where Quake's rules say they must appear, then check the
/// identifier target pixel by pixel. Each object is drawn with the cull mode and viewport depth range
/// ``Calibration`` gives for it.
///
/// ```swift
/// let wall = CalibrationObject.quad(
///     id: 1, topLeft: Vector3(100, 50, 50), topRight: Vector3(100, 0, 50),
///     bottomRight: Vector3(100, 0, 0), bottomLeft: Vector3(100, 50, 0))
/// ```
struct CalibrationObject {
    /// The object's number, written into every pixel it covers.
    var id: UInt32

    /// The corners of its triangles, three for each.
    var corners: [CalibrationVertex]

    /// The sides of it that are left out, as a material's `cull` setting says.
    var culling: MaterialDefinition.Culling

    /// The span of the depth buffer it is drawn into.
    var depthRange: Calibration.DepthRange

    /// Returns a quadrilateral, its corners given clockwise as seen from its front.
    ///
    /// Clockwise from the front is Quake's winding for a front side (`WindingPlane`, `cm_polylib.c`). The image
    /// is stretched over it with texture coordinate (0, 0) at `topLeft` and (1, 1) at `bottomRight`. Given in
    /// the other order, the same corners make a quadrilateral whose front faces the other way.
    ///
    /// - Parameters:
    ///   - id: The object's number, at least 1.
    ///   - topLeft: The corner that shows the image's first texel.
    ///   - topRight: The next corner clockwise.
    ///   - bottomRight: The corner opposite `topLeft`.
    ///   - bottomLeft: The last corner.
    ///   - culling: The side left out.
    ///   - depthRange: The span of the depth buffer it is drawn into.
    /// - Returns: The object, as two triangles.
    static func quad(
        id: UInt32, topLeft: Vector3, topRight: Vector3, bottomRight: Vector3, bottomLeft: Vector3,
        culling: MaterialDefinition.Culling = .back, depthRange: Calibration.DepthRange = .full
    ) -> CalibrationObject {
        let corners = [
            CalibrationVertex(position: topLeft, textureCoordinate: SIMD2(0, 0), objectID: id),
            CalibrationVertex(position: topRight, textureCoordinate: SIMD2(1, 0), objectID: id),
            CalibrationVertex(position: bottomRight, textureCoordinate: SIMD2(1, 1), objectID: id),
            CalibrationVertex(position: bottomLeft, textureCoordinate: SIMD2(0, 1), objectID: id),
        ]
        return CalibrationObject(
            id: id, corners: [corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]],
            culling: culling, depthRange: depthRange)
    }
}

/// What the calibration scene drew: the colour of every pixel and the number of the object that covers it.
///
/// ``CalibrationScene/render(_:clipFromObject:viewport:)`` returns one. Both arrays hold rows from the top.
///
/// ```swift
/// let picture = try scene.render(objects, clipFromObject: matrix, viewport: viewport)
/// let id = picture.objectID(x: 20, y: 20)
/// ```
struct CalibrationPicture: Equatable {
    /// The width in pixels.
    let width: Int

    /// The height in pixels.
    let height: Int

    /// The colours, four bytes for each pixel: red, green, blue and alpha.
    let colours: [UInt8]

    /// The object numbers, one for each pixel; 0 where no object was drawn.
    let objectIDs: [UInt32]

    /// Returns the number of the object at a pixel; 0 for none.
    ///
    /// - Parameters:
    ///   - x: The column, from the left.
    ///   - y: The row, from the top.
    /// - Returns: The object's number.
    func objectID(x: Int, y: Int) -> UInt32 {
        objectIDs[y * width + x]
    }

    /// Returns the colour at a pixel.
    ///
    /// - Parameters:
    ///   - x: The column, from the left.
    ///   - y: The row, from the top.
    /// - Returns: Red, green, blue and alpha.
    func colour(x: Int, y: Int) -> SIMD4<UInt8> {
        let start = (y * width + x) * 4
        return SIMD4(colours[start], colours[start + 1], colours[start + 2], colours[start + 3])
    }
}
