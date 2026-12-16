// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Foundation
import Quake3Game

/// The surfaces of entities that are one generated surface each: sprites, beams, rails and lightning
/// (`RB_SurfaceEntity`, `tr_surface.c`).
///
/// The front end adds these entities whole (``DrawSource/entity(_:)``); the planner asks for their points and
/// triangles here, in the world's space, as id's back end made them in `tess`. Each piece is a run of points with
/// triangles indexing into it, and the planner makes room for each piece on its own, as id checked for overflow
/// before each quad. A beam is not a piece: id drew it straight to OpenGL, red and added, whatever the entity's
/// material, so it comes back as a strip of its own.
///
/// ```swift
/// let pieces = EffectSurfaces.pieces(of: entity, view: EffectSurfaces.View(origin: eye, axis: axis))
/// ```
enum EffectSurfaces {
    /// The kind of a sprite (`RT_SPRITE`).
    static let sprite: Int32 = 2

    /// The kind of a beam (`RT_BEAM`).
    static let beam: Int32 = 3

    /// The kind of a rail's core (`RT_RAIL_CORE`).
    static let railCore: Int32 = 4

    /// The kind of a rail's rings (`RT_RAIL_RINGS`).
    static let railRings: Int32 = 5

    /// The kind of a lightning bolt (`RT_LIGHTNING`).
    static let lightning: Int32 = 6

    /// What the surfaces read about the view and the rail cvars.
    struct View {
        /// The viewer's origin in the world (`viewParms.or.origin`).
        var origin: Vector3

        /// The viewer's axes in the world (`viewParms.or.axis`).
        var axis: Axis

        /// A Boolean value that indicates whether the view is seen in a mirror, which turns sprites over.
        var isMirror = false

        /// The width of a rail's rings (`r_railWidth`).
        var railWidth: Int32 = 16

        /// The width of a rail's core (`r_railCoreWidth`).
        var railCoreWidth: Int32 = 6

        /// The length of each ring of a rail (`r_railSegmentLength`).
        var railSegmentLength: Float = 32
    }

    /// A run of points and the triangles that index into it, from 0.
    struct Piece: Equatable {
        /// The points.
        var vertices: [SurfaceVertex] = []

        /// Three indexes into ``vertices`` for each triangle.
        var indexes: [UInt32] = []
    }

    /// Returns the pieces of an entity's surface, in the order id added them to `tess`.
    ///
    /// Points id never wrote keep what the port can rely on: a zero normal and lightmap coordinate, and an alpha
    /// of 255 for the rail's and lightning's colours, whose alpha id left as the last surface had it.
    ///
    /// - Parameters:
    ///   - entity: The entity: a sprite, rail core, rail rings or lightning bolt.
    ///   - view: The view and the rail cvars.
    /// - Returns: The pieces; none for a beam, which ``beamStrip(of:)`` draws, or for another kind.
    static func pieces(of entity: RenderEntity, view: View) -> [Piece] {
        switch entity.type {
        case sprite: [spritePiece(entity, view: view)]
        case railCore: [railCorePiece(entity, view: view)]
        case railRings: railRingPieces(entity, view: view)
        case lightning: lightningPieces(entity, view: view)
        default: []
        }
    }

    /// Returns a sprite's quad, turned to face the viewer and by the entity's rotation (`RB_SurfaceSprite`).
    ///
    /// - Parameters:
    ///   - entity: The sprite.
    ///   - view: The view.
    /// - Returns: The quad.
    private static func spritePiece(_ entity: RenderEntity, view: View) -> Piece {
        let radius = entity.radius
        var left: Vector3
        let up: Vector3
        if entity.rotation == 0 {
            left = view.axis.left * radius
            up = view.axis.up * radius
        } else {
            // M_PI * rotation / 180 in double, kept as a float; sin and cos in double.
            let angle = Float(Double.pi * Double(entity.rotation) / 180)
            let sine = Float(sin(Double(angle)))
            let cosine = Float(cos(Double(angle)))
            left = view.axis.left * (cosine * radius)
            left = left + view.axis.up * (-sine * radius)
            let turned = view.axis.up * (cosine * radius)
            up = turned + view.axis.left * (sine * radius)
        }
        if view.isMirror { left = Vector3.zero - left }
        return quad(
            origin: entity.origin, left: left, up: up, colour: entity.shaderColour,
            normal: Vector3.zero - view.axis.forward)
    }

    /// Returns a quad of four corners and two triangles, with the image's whole square (`RB_AddQuadStampExt`).
    ///
    /// - Parameters:
    ///   - origin: The quad's centre.
    ///   - left: Half its width, towards its left edge.
    ///   - up: Half its height, towards its top edge.
    ///   - colour: Every corner's colour.
    ///   - normal: Every corner's normal.
    /// - Returns: The quad.
    static func quad(
        origin: Vector3, left: Vector3, up: Vector3, colour: SIMD4<UInt8>, normal: Vector3
    ) -> Piece {
        let corners = [
            (origin + left + up, SIMD2<Float>(0, 0)), (origin - left + up, SIMD2<Float>(1, 0)),
            (origin - left - up, SIMD2<Float>(1, 1)), (origin + left - up, SIMD2<Float>(0, 1)),
        ]
        return Piece(
            vertices: corners.map { corner in
                SurfaceVertex(
                    position: corner.0, normal: normal, texture: corner.1, lightmap: corner.1, colour: colour)
            },
            indexes: [0, 1, 3, 3, 1, 2])
    }

    /// Returns a rail's core, a strip turned to face the viewer along the shot (`RB_SurfaceRailCore`).
    ///
    /// - Parameters:
    ///   - entity: The rail: from `oldOrigin` to `origin`.
    ///   - view: The view and the core's width.
    /// - Returns: The strip.
    private static func railCorePiece(_ entity: RenderEntity, view: View) -> Piece {
        let start = entity.oldOrigin
        let end = entity.origin
        var direction = end - start
        let length = Int32(truncatingFloat: direction.normalize())
        let right = side(from: start, to: end, viewOrigin: view.origin)
        return core(
            start: start, end: end, up: right, length: length, width: Float(view.railCoreWidth),
            colour: entity.shaderColour)
    }

    /// Returns a lightning bolt: four cores, each turned 45 degrees about the bolt from the last
    /// (`RB_SurfaceLightningBolt`).
    ///
    /// - Parameters:
    ///   - entity: The bolt: from `origin` to `oldOrigin`.
    ///   - view: The view.
    /// - Returns: The four cores.
    private static func lightningPieces(_ entity: RenderEntity, view: View) -> [Piece] {
        let start = entity.origin
        let end = entity.oldOrigin
        var direction = end - start
        let length = Int32(truncatingFloat: direction.normalize())
        var right = side(from: start, to: end, viewOrigin: view.origin)
        var pieces: [Piece] = []
        for _ in 0..<4 {
            pieces.append(
                core(start: start, end: end, up: right, length: length, width: 8, colour: entity.shaderColour))
            right = right.rotated(about: direction, degrees: 45)
        }
        return pieces
    }

    /// Returns the unit vector across a line as the viewer sees it: the cross product of the directions to its
    /// ends.
    ///
    /// - Parameters:
    ///   - start: The line's start.
    ///   - end: Its end.
    ///   - viewOrigin: The viewer's origin.
    /// - Returns: The vector.
    private static func side(from start: Vector3, to end: Vector3, viewOrigin: Vector3) -> Vector3 {
        var toStart = start - viewOrigin
        toStart.normalize()
        var toEnd = end - viewOrigin
        toEnd.normalize()
        var right = toStart.cross(toEnd)
        right.normalize()
        return right
    }

    /// Returns one strip of a core: four points and two triangles (`DoRailCore`).
    ///
    /// The near edge's first point is a quarter as bright, as in id; its texture repeats every 256 units.
    ///
    /// - Parameters:
    ///   - start: The strip's start.
    ///   - end: Its end.
    ///   - up: The unit vector across it.
    ///   - length: Its length, cut to a whole number as id's `int` held it.
    ///   - width: Half its width.
    ///   - colour: The entity's colour; only red, green and blue are used.
    /// - Returns: The strip.
    private static func core(
        start: Vector3, end: Vector3, up: Vector3, length: Int32, width: Float, colour: SIMD4<UInt8>
    ) -> Piece {
        let repeats = Float(length) / 256
        let full = SIMD4(colour.x, colour.y, colour.z, 255)
        // shaderRGBA * 0.25 is a double, cut to a byte.
        let quarter = SIMD4(
            UInt8(Double(colour.x) * 0.25), UInt8(Double(colour.y) * 0.25), UInt8(Double(colour.z) * 0.25), 255)
        let points: [(Vector3, SIMD2<Float>, SIMD4<UInt8>)] = [
            (start + up * width, SIMD2(0, 0), quarter), (start + up * -width, SIMD2(0, 1), full),
            (end + up * width, SIMD2(repeats, 0), full), (end + up * -width, SIMD2(repeats, 1), full),
        ]
        return Piece(
            vertices: points.map { SurfaceVertex(position: $0.0, normal: .zero, texture: $0.1, colour: $0.2) },
            indexes: [0, 1, 2, 2, 1, 3])
    }

    /// Returns a rail's rings: one quad for each segment of the shot (`RB_SurfaceRailRings` and `DoRailDiscs`).
    ///
    /// - Parameters:
    ///   - entity: The rail: from `oldOrigin` to `origin`.
    ///   - view: The ring width and segment length.
    /// - Returns: A quad for each ring; a long shot skips its first segment, as id did.
    private static func railRingPieces(_ entity: RenderEntity, view: View) -> [Piece] {
        let start = entity.oldOrigin
        var direction = entity.origin - start
        let length = Int32(truncatingFloat: direction.normalize())
        let (right, up) = direction.perpendicularPair
        var segments = Int32(truncatingFloat: Float(length) / view.railSegmentLength)
        if segments <= 0 { segments = 1 }
        let step = direction * view.railSegmentLength
        if segments > 1 { segments -= 1 }
        let width = Float(view.railWidth)
        var corners: [Vector3] = (0..<4).map { corner in
            // DEG2RAD in double; cos and sin in double, kept as floats.
            let angle = Double(45 + corner * 90) * Double.pi / 180
            let cosine = Float(cos(angle))
            let sine = Float(sin(angle))
            let offset = (right * cosine + up * sine) * Float(0.25) * width
            return segments > 1 ? start + offset + step : start + offset
        }
        var pieces: [Piece] = []
        for _ in 0..<segments {
            var piece = Piece(indexes: [0, 1, 3, 3, 1, 2])
            for corner in 0..<4 {
                let texture = SIMD2<Float>(corner < 2 ? 1 : 0, corner != 0 && corner != 3 ? 1 : 0)
                let colour = SIMD4(entity.shaderColour.x, entity.shaderColour.y, entity.shaderColour.z, 255)
                piece.vertices.append(
                    SurfaceVertex(position: corners[corner], normal: .zero, texture: texture, colour: colour))
                corners[corner] = corners[corner] + step
            }
            pieces.append(piece)
        }
        return pieces
    }

    /// Returns a beam's strip of six sides, as points in strip order (`RB_SurfaceBeam`).
    ///
    /// As in id, the sides start around the world's origin, not the beam's: id left the line that moved them out
    /// of its code. Each side is 4 units out, and runs the length of the beam.
    ///
    /// - Parameter entity: The beam: from `origin` towards `oldOrigin`.
    /// - Returns: The 14 points of the strip, or none for a beam of no length.
    static func beamStrip(of entity: RenderEntity) -> [Vector3] {
        let direction = entity.oldOrigin - entity.origin
        var normalised = direction
        guard normalised.normalize() != 0 else { return [] }
        let out = normalised.perpendicular * 4
        var starts: [Vector3] = []
        var ends: [Vector3] = []
        for side in 0..<6 {
            // (360.0 / NUM_BEAM_SEGS) * i is a double, passed as a float.
            let point = out.rotated(about: normalised, degrees: Float(360.0 / 6 * Double(side)))
            starts.append(point)
            ends.append(point + direction)
        }
        return (0...6).flatMap { [starts[$0 % 6], ends[$0 % 6]] }
    }
}

extension Int32 {
    /// Creates an integer from a float with its fraction cut off, as C's cast does.
    ///
    /// - Parameter value: The float; the port's values always fit.
    init(truncatingFloat value: Float) { self = CConversion.truncated(value) }
}
