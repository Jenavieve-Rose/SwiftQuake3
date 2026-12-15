// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// The most marks kept at once (`MAX_MARK_POLYS`).
    static let markCapacity = 256

    /// The most corners of one mark (`MAX_VERTS_ON_POLY`).
    static let markCornerCapacity = 10

    /// Removes every mark (`CG_InitMarkPolys`, `cg_marks.c`).
    mutating func clearMarks() { marks = [] }

    /// Makes a mark where a shot or fragment hits the world, one polygon for each piece of surface it covers
    /// (`CG_ImpactMark`, `cg_marks.c`).
    ///
    /// When the 256 marks are all in use, every mark made at the same time as the oldest goes.
    ///
    /// - Parameters:
    ///   - shader: The mark's shader.
    ///   - origin: The mark's centre.
    ///   - direction: The surface's normal there.
    ///   - orientation: The mark's turn about the normal, in degrees.
    ///   - colour: Its red, green, blue and alpha, each from 0 to 1.
    ///   - isAlphaFade: Whether it fades by its alpha rather than its colour.
    ///   - radius: Its half size, above 0.
    ///   - isTemporary: Whether it is drawn this frame only, as a shadow is.
    /// - Throws: `EngineError.drop(_:)` when `radius` is not above 0.
    mutating func impactMark(
        shader: Int32, origin: Vector3, direction: Vector3, orientation: Float, colour: SIMD4<Float>,
        isAlphaFade: Bool, radius: Float, isTemporary: Bool
    ) throws(EngineError) {
        if variable(.marks).integer == 0 { return }
        if radius <= 0 { throw error("CG_ImpactMark called with <= 0 radius") }
        let forward = direction.normalized
        let perpendicular = ClientMath.perpendicular(to: forward)
        let up = ClientMath.rotate(perpendicular, around: forward, degrees: orientation)
        let left = forward.cross(up)
        let scale = 0.5 / radius
        var corners = [Vector3](repeating: .zero, count: 4)
        for axis in 0..<3 {
            corners[0][axis] = origin[axis] - radius * left[axis] - radius * up[axis]
            corners[1][axis] = origin[axis] + radius * left[axis] - radius * up[axis]
            corners[2][axis] = origin[axis] + radius * left[axis] + radius * up[axis]
            corners[3][axis] = origin[axis] - radius * left[axis] + radius * up[axis]
        }
        let found = services.markFragments(
            points: corners, projection: direction * -20, maximumPoints: 384, maximumFragments: 128)
        let bytes = SIMD4(
            RenderEntity.colourByte(colour.x * 255), RenderEntity.colourByte(colour.y * 255),
            RenderEntity.colourByte(colour.z * 255), RenderEntity.colourByte(colour.w * 255))
        for fragment in found.fragments {
            let count = min(Int(fragment.pointCount), Self.markCornerCapacity)
            var vertices: [PolygonVertex] = []
            for corner in 0..<count {
                let position = found.points[Int(fragment.firstPoint) + corner]
                let delta = position - origin
                vertices.append(
                    PolygonVertex(
                        position: position,
                        textureCoordinates: SIMD2(0.5 + delta.dot(left) * scale, 0.5 + delta.dot(up) * scale),
                        colour: bytes))
            }
            if isTemporary {
                services.addPolygons(shader: shader, vertexCount: Int32(count), vertices: vertices, count: 1)
                continue
            }
            if marks.count == Self.markCapacity, let oldest = marks.last?.time {
                while marks.last?.time == oldest { marks.removeLast() }
            }
            marks.insert(
                MarkPolygon(
                    time: view.time, shader: shader, isAlphaFade: isAlphaFade, colour: colour, vertices: vertices),
                at: 0)
        }
    }

    /// Draws every mark, newest first, fading each over its last second and an energy mark's glow over its
    /// first three, and removes those older than ten seconds (`CG_AddMarks`, `cg_marks.c`).
    mutating func addMarks() {
        if variable(.marks).integer == 0 { return }
        var kept: [MarkPolygon] = []
        for var mark in marks {
            if view.time > mark.time + Self.markTotalTime { continue }
            if mark.shader == level.media.shaders.energyMarkShader {
                var fade = Int32(truncating: 450 - 450 * (Float(view.time - mark.time) / 3000))
                if fade < 255 {
                    if fade < 0 { fade = 0 }
                    if mark.vertices.first?.colour.x != 0 {
                        setColour(of: &mark, fade: fade)
                    }
                }
            }
            let remaining = mark.time + Self.markTotalTime - view.time
            if remaining < Self.markFadeTime {
                let fade = 255 * remaining / Self.markFadeTime
                if mark.isAlphaFade {
                    for index in mark.vertices.indices {
                        mark.vertices[index].colour.w = UInt8(truncatingIfNeeded: fade)
                    }
                } else {
                    setColour(of: &mark, fade: fade)
                }
            }
            services.addPolygons(
                shader: mark.shader, vertexCount: Int32(mark.vertices.count), vertices: mark.vertices, count: 1)
            kept.append(mark)
        }
        marks = kept
    }

    /// Sets the red, green and blue of a mark's corners to its colour times `fade`.
    ///
    /// - Parameters:
    ///   - mark: The mark.
    ///   - fade: The brightness, from 0 to 255.
    private func setColour(of mark: inout MarkPolygon, fade: Int32) {
        let scale = Float(fade)
        for index in mark.vertices.indices {
            mark.vertices[index].colour.x = RenderEntity.colourByte(mark.colour.x * scale)
            mark.vertices[index].colour.y = RenderEntity.colourByte(mark.colour.y * scale)
            mark.vertices[index].colour.z = RenderEntity.colourByte(mark.colour.z * scale)
        }
    }

    /// The milliseconds a mark lasts (`MARK_TOTAL_TIME`).
    static let markTotalTime: Int32 = 10000

    /// The milliseconds a mark takes to fade out at the end of its life (`MARK_FADE_TIME`).
    static let markFadeTime: Int32 = 1000
}
