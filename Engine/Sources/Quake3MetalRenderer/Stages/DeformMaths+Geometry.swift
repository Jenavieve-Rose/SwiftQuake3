// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

extension DeformMaths {
    /// The pairs of a quad's corners that are its sides and diagonals, as `Autosprite2Deform` tries them
    /// (`edgeVerts`).
    static let quadEdges: [(Int, Int)] = [(0, 1), (0, 2), (0, 3), (1, 2), (1, 3), (2, 3)]

    /// Rebuilds each quad of a batch as a square facing the viewer (`AutospriteDeform`, `tr_shade_calc.c`).
    ///
    /// Each quad becomes a square round its centre, as wide as the distance from its first corner to the centre
    /// over √2, turned to the viewer's left and up (in the entity's space, and mirrored in a mirror), shrunk by a
    /// scaled entity's axis, and stamped with its first corner's colour and the whole image. id read past the end
    /// of a batch that wasn't whole quads; the port drops the corners left over.
    ///
    /// - Parameters:
    ///   - vertices: The batch's vertices, replaced by the squares'.
    ///   - indexes: The batch's indexes, replaced by two triangles for each square.
    ///   - material: The material's name, for the warnings.
    ///   - scene: The viewer and the entity.
    ///   - notices: Where id's warnings about a batch that isn't whole quads are added.
    static func autosprite(
        _ vertices: inout [SurfaceVertex], indexes: inout [UInt32], material: String, scene: DeformScene,
        notices: inout [ConsoleNotice]
    ) {
        warnAboutQuads(vertices.count, indexes.count, kind: "Autosprite", material: material, notices: &notices)
        let old = vertices
        vertices.removeAll(keepingCapacity: true)
        indexes.removeAll(keepingCapacity: true)
        let leftDirection = scene.local(scene.viewAxis.left)
        let upDirection = scene.local(scene.viewAxis.up)
        for first in stride(from: 0, to: old.count - 3, by: 4) {
            let corners = (0..<4).map { old[first + $0].point }
            let centre = Float(0.25) * (((corners[0] + corners[1]) + corners[2]) + corners[3])
            let radius = (corners[0] - centre).length * 0.707
            var left = leftDirection * radius
            var up = upDirection * radius
            if scene.isMirror { left = Vector3.zero - left }
            if scene.hasUnnormalisedAxes {
                let length = scene.entityAxis.forward.length
                let scale: Float = length == 0 ? 0 : 1 / length
                left *= scale
                up *= scale
            }
            stampQuad(
                &vertices, indexes: &indexes, origin: centre, left: left, up: up, colour: old[first].colour,
                texture: SIMD4(0, 0, 1, 1), scene: scene)
        }
    }

    /// Turns each quad round the line along its middle to face the viewer (`Autosprite2Deform`).
    ///
    /// The quad's two shortest edges are found; the line between their middles stays, and each of those edges is
    /// laid across the view at its own length, in the direction its first triangle winds it. The quads keep their
    /// vertices and indexes. id read past the end of a batch that wasn't whole quads; the port leaves the corners
    /// left over alone.
    ///
    /// - Parameters:
    ///   - vertices: The batch's vertices, moved in place.
    ///   - indexes: The batch's indexes, six for each quad, which say which way round each edge runs.
    ///   - material: The material's name, for the warnings.
    ///   - scene: The viewer and the entity.
    ///   - notices: Where id's warnings about a batch that isn't whole quads are added.
    static func longSprite(
        _ vertices: inout [SurfaceVertex], indexes: [UInt32], material: String, scene: DeformScene,
        notices: inout [ConsoleNotice]
    ) {
        warnAboutQuads(vertices.count, indexes.count, kind: "Autosprite2", material: material, notices: &notices)
        let forward = scene.local(scene.viewAxis.forward)
        for first in stride(from: 0, to: vertices.count - 3, by: 4) {
            let indexStart = first / 4 * 6
            var points = (0..<4).map { vertices[first + $0].point }
            // The two shortest edges, by squared length; the first of equal lengths wins.
            var lengths: [Float] = [999_999, 999_999]
            var numbers = [0, 0]
            for (edge, ends) in quadEdges.enumerated() {
                let side = points[ends.0] - points[ends.1]
                let length = side.dot(side)
                if length < lengths[0] {
                    (numbers[1], lengths[1]) = (numbers[0], lengths[0])
                    (numbers[0], lengths[0]) = (edge, length)
                } else if length < lengths[1] {
                    (numbers[1], lengths[1]) = (edge, length)
                }
            }
            let middles = numbers.map { number in
                let ends = quadEdges[number]
                return Float(0.5) * (points[ends.0] + points[ends.1])
            }
            var minor = (middles[1] - middles[0]).cross(forward)
            minor.normalize()
            for side in 0..<2 {
                let ends = quadEdges[numbers[side]]
                let half = 0.5 * Double(lengths[side]).squareRoot()
                // The edge keeps its direction when a triangle of this quad runs from its first end to its second.
                let runsForward = (0..<5).contains { step in
                    let at = indexStart + step
                    return at + 1 < indexes.count && indexes[at] == UInt32(first + ends.0)
                        && indexes[at + 1] == UInt32(first + ends.1)
                }
                let sign: Double = runsForward ? -1 : 1
                points[ends.0] = movedAsId(middles[side], by: sign * half, along: minor)
                points[ends.1] = movedAsId(middles[side], by: -sign * half, along: minor)
            }
            for corner in 0..<4 { vertices[first + corner].position = SIMD4(points[corner], 1) }
        }
    }

    /// Replaces a batch with a line of text on its first quad (`DeformText`).
    ///
    /// The characters are laid right to left from the end, each a square three quarters of half the quad's
    /// height wide, across the quad's first normal; spaces take room but draw nothing. Each takes its cell of
    /// the 16 × 16 character sheet. A batch of fewer than four vertices, which id read past, is left alone.
    ///
    /// - Parameters:
    ///   - text: The text's bytes.
    ///   - vertices: The batch's vertices, replaced by the characters'.
    ///   - indexes: The batch's indexes, replaced.
    ///   - scene: The viewer, whose forward direction gives the normals.
    static func text(_ text: [UInt8], vertices: inout [SurfaceVertex], indexes: inout [UInt32], scene: DeformScene) {
        guard vertices.count >= 4 else { return }
        var width = vertices[0].direction.cross(Vector3(0, 0, -1))
        var middle = Vector3.zero
        var bottom: Float = 999_999
        var top: Float = -999_999
        for corner in vertices[0..<4] {
            middle = corner.point + middle
            bottom = min(bottom, corner.point.z)
            top = max(top, corner.point.z)
        }
        var origin = middle * 0.25
        let height = Vector3(0, 0, (top - bottom) * 0.5)
        width *= height.z * -0.75
        origin += width * Float(text.count - 1)
        vertices.removeAll(keepingCapacity: true)
        indexes.removeAll(keepingCapacity: true)
        for character in text {
            if character != UInt8(ascii: " ") {
                let row = Float(Int(character >> 4)) * 0.0625
                let column = Float(Int(character & 15)) * 0.0625
                stampQuad(
                    &vertices, indexes: &indexes, origin: origin, left: width, up: height,
                    colour: SIMD4(repeating: 255), texture: SIMD4(column, row, column + 0.0625, row + 0.0625),
                    scene: scene)
            }
            origin += width * -2
        }
    }

    /// Adds a quad round a centre (`RB_AddQuadStampExt`, `tr_surface.c`).
    ///
    /// The corners go left and up, right and up, right and down, left and down; both texture coordinate sets get
    /// the same corners of the image, every normal faces the viewer, and every corner has the colour.
    ///
    /// - Parameters:
    ///   - vertices: Where the four vertices are added.
    ///   - indexes: Where the two triangles are added.
    ///   - origin: The centre.
    ///   - left: Half the quad's width, towards its left.
    ///   - up: Half its height, upwards.
    ///   - colour: The colour of every corner.
    ///   - texture: The image's corners: the first s and t, then the second.
    ///   - scene: The viewer, whose reversed forward direction is the normal.
    static func stampQuad(
        _ vertices: inout [SurfaceVertex], indexes: inout [UInt32], origin: Vector3, left: Vector3, up: Vector3,
        colour: SIMD4<UInt8>, texture: SIMD4<Float>, scene: DeformScene
    ) {
        let first = UInt32(vertices.count)
        indexes += [first, first + 1, first + 3, first + 3, first + 1, first + 2]
        let normal = Vector3.zero - scene.viewAxis.forward
        let corners = [(origin + left) + up, (origin - left) + up, (origin - left) - up, (origin + left) - up]
        let coordinates = [
            SIMD2(texture.x, texture.y), SIMD2(texture.z, texture.y), SIMD2(texture.z, texture.w),
            SIMD2(texture.x, texture.w),
        ]
        for (corner, coordinate) in zip(corners, coordinates) {
            vertices.append(
                SurfaceVertex(
                    position: corner, normal: normal, texture: coordinate, lightmap: coordinate, colour: colour))
        }
    }

    /// Returns a point moved along a direction by a distance in double, then rounded, as id's `VectorMA` with a
    /// double scale.
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - distance: How far.
    ///   - direction: The direction.
    /// - Returns: The moved point.
    private static func movedAsId(_ point: Vector3, by distance: Double, along direction: Vector3) -> Vector3 {
        Vector3(
            Float(Double(point.x) + Double(direction.x) * distance),
            Float(Double(point.y) + Double(direction.y) * distance),
            Float(Double(point.z) + Double(direction.z) * distance))
    }

    /// Adds id's warnings for a sprite batch whose vertices aren't whole quads or whose indexes aren't six for
    /// each.
    ///
    /// - Parameters:
    ///   - vertexCount: The batch's vertices.
    ///   - indexCount: The batch's indexes.
    ///   - kind: `Autosprite` or `Autosprite2`.
    ///   - material: The material's name.
    ///   - notices: Where the warnings are added.
    private static func warnAboutQuads(
        _ vertexCount: Int, _ indexCount: Int, kind: String, material: String, notices: inout [ConsoleNotice]
    ) {
        if vertexCount & 3 != 0 { notices.append(ConsoleNotice("\(kind) shader \(material) had odd vertex count")) }
        if indexCount != (vertexCount >> 2) * 6 {
            notices.append(ConsoleNotice("\(kind) shader \(material) had odd index count"))
        }
    }
}
