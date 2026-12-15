// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Foundation
import Testing
import simd

@testable import Quake3MetalRenderer

/// The calibration's matrices and tables on the CPU (chunk 9.2), against id's own definitions.
@Suite("Calibration maths")
struct CalibrationMathTests {
    /// Returns a point moved by a matrix and divided by its *w*.
    ///
    /// - Parameters:
    ///   - matrix: The matrix.
    ///   - point: The point.
    /// - Returns: The moved point's *x*, *y* and *z* over *w*.
    private func transform(_ matrix: simd_float4x4, _ point: Vector3) -> Vector3 {
        let moved = matrix * SIMD4(point, 1)
        return Vector3(moved.x, moved.y, moved.z) / moved.w
    }

    @Test("The view matrix turns forward, left and up into OpenGL's −Z, −X and +Y")
    func viewAxes() {
        let view = Calibration.viewMatrix(origin: Vector3(5, 6, 7), axis: .identity)
        #expect(transform(view, Vector3(6, 6, 7)) == Vector3(0, 0, -1))
        #expect(transform(view, Vector3(5, 7, 7)) == Vector3(-1, 0, 0))
        #expect(transform(view, Vector3(5, 6, 8)) == Vector3(0, 1, 0))
    }

    @Test("The projection puts the near plane at depth 0 and the far plane at depth 1")
    func projectionDepth() {
        let projection = Calibration.projectionMatrix(fieldOfViewX: 90, fieldOfViewY: 60, zNear: 4, zFar: 2_048)
        let near = transform(projection, Vector3(0, 0, -4))
        let far = transform(projection, Vector3(0, 0, -2_048))
        #expect(abs(near.z) < 1e-6)
        #expect(abs(far.z - 1) < 1e-6)
        // The edges of a 90° field of view are at 45°.
        let edge = transform(projection, Vector3(100, 0, -100))
        #expect(abs(edge.x - 1) < 1e-6)
    }

    @Test("Culling follows GL_Cull, mirrors turned round")
    func culling() {
        #expect(Calibration.cullMode(for: .back, isMirror: false) == .back)
        #expect(Calibration.cullMode(for: .front, isMirror: false) == .front)
        #expect(Calibration.cullMode(for: .none, isMirror: false) == .none)
        #expect(Calibration.cullMode(for: .back, isMirror: true) == .front)
        #expect(Calibration.cullMode(for: .front, isMirror: true) == .back)
        #expect(Calibration.cullMode(for: .none, isMirror: true) == .none)
    }

    @Test("A viewport keeps the game's top-left origin and its depth range")
    func viewport() {
        let viewport = Calibration.viewport(x: 8, y: 4, width: 32, height: 16, depthRange: .weapon)
        #expect(viewport.originX == 8 && viewport.originY == 4)
        #expect(viewport.width == 32 && viewport.height == 16)
        #expect(viewport.znear == 0 && viewport.zfar == 0.3)
    }
}
