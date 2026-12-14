// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

/// Cases of the math that random inputs never reach: zeros, limits and values outside an integer's range.
@Suite("Math edge cases")
struct QuakeMathTests {
    @Test("Normalizing a zero vector returns 0 and leaves zero")
    func normalizesZero() {
        var vector = Vector3.zero
        #expect(vector.normalize() == 0)
        #expect(vector == .zero)
    }

    @Test(
        "A vertical or axial direction has the angles vectoangles gives",
        arguments: [
            (Vector3(0, 0, 5), Angles(pitch: -90, yaw: 0, roll: 0)),
            (Vector3(0, 0, -5), Angles(pitch: -270, yaw: 0, roll: 0)),
            (Vector3(0, 0, 0), Angles(pitch: -270, yaw: 0, roll: 0)),
            (Vector3(0, 2, 0), Angles(pitch: 0, yaw: 90, roll: 0)),
            (Vector3(0, -2, 0), Angles(pitch: 0, yaw: 270, roll: 0)),
        ]
    )
    func anglesOfAxialDirections(direction: Vector3, expected: Angles) {
        #expect(Angles(direction: direction) == expected)
    }

    @Test("Three points on a line make no plane")
    func rejectsDegeneratePlane() {
        #expect(Plane(through: Vector3(0, 0, 0), Vector3(1, 1, 1), Vector3(2, 2, 2)) == nil)
    }

    @Test("A plane knows its kind and the signs of its normal")
    func classifiesPlanes() {
        #expect(Plane(normal: Vector3(1, 0, 0), distance: 0).kind == .x)
        #expect(Plane(normal: Vector3(0, 0, 1), distance: 0).kind == .z)
        #expect(Plane(normal: Vector3(-1, 0, 0), distance: 0).kind == .nonAxial)
        #expect(Plane(normal: Vector3(-1, 0.5, -1), distance: 0).signBits == 0b101)
    }

    @Test("Empty bounds hold nothing until a point is added")
    func growsBounds() {
        var bounds = Bounds.empty
        #expect(bounds.minimum == Vector3(repeating: 99999))
        #expect(bounds.maximum == Vector3(repeating: -99999))
        bounds.insert(Vector3(1, 2, 3))
        bounds.insert(Vector3(-1, 5, 3))
        #expect(bounds == Bounds(minimum: Vector3(-1, 2, 3), maximum: Vector3(1, 5, 3)))
    }

    @Test("A byte outside the direction table stands for the zero vector")
    func decodesByteDirections() {
        #expect(ByteDirection.vector(at: 5) == Vector3(0, 0, 1))
        #expect(ByteDirection.vector(at: -1) == .zero)
        #expect(ByteDirection.vector(at: 162) == .zero)
        #expect(ByteDirection.index(nearest: .zero) == 0)
    }

    @Test("Angles too large for an integer, infinite or NaN don't trap or hang")
    func survivesExtremeAngles() {
        for angle: Float in [1e30, -1e30, .infinity, -.infinity, .nan] {
            #expect((0..<360).contains(QuakeAngle.quantized(angle)))
            _ = QuakeAngle.subtract(angle, 0)
        }
    }

    @Test(
        "A float outside Int32's range converts to its minimum, as on the x86 processors id shipped for",
        arguments: [(1.9, 1), (-1.9, -1), (2_147_483_647, .max), (2_147_483_648, .min), (-3e9, .min), (.nan, .min)]
            as [(Double, Int32)]
    )
    func convertsToInteger(value: Double, expected: Int32) {
        #expect(Int32(truncatingLikeX86: value) == expected)
    }

    @Test("The identity axis leaves a vector alone, and turning it is a matrix product")
    func rotatesWithAxis() {
        let axis = Axis(Angles(pitch: 0, yaw: 90, roll: 0))
        #expect(Axis.identity.components(of: Vector3(1, 2, 3)) == Vector3(1, 2, 3))
        #expect(Axis.identity.multiplied(by: axis) == axis)
        #expect(axis.transposed.transposed == axis)
    }
}
