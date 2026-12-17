// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3MetalRenderer
import Quake3TestSupport
import Testing

/// Proves the references of Phase 14F's fog: per-pixel fog equals id's at the vertices (T14F.1), and the
/// volumetric fog's maths fogs a plain volume exactly as id's curve does (the reference half of T14F.2).
///
/// id's own per-vertex maths, ``FogVectors/coordinates(of:)`` and ``FogTable/factor(s:t:)``, equal id's C bit
/// for bit (T11.4, `assets-fog.txt`), so they are the oracle here.
@Suite("Fog references (T14F.1, T14F.2)")
struct FogVolumeMathsTests {
    /// The fogs the per-pixel test looks through: a level surface, none, and a tilted one, as `assets-fog.script`.
    static let surfaces: [SIMD4<Float>?] = [
        SIMD4(0, 0, -1, -64), nil, SIMD4(0.6, 0, -0.8, -40),
    ]

    /// Returns a seeded random point in a 1,024-unit cube round the origin.
    ///
    /// - Parameter generator: The generator.
    /// - Returns: The point.
    static func point(_ generator: inout SeededGenerator) -> Vector3 {
        Vector3(
            Float.random(in: -512...512, using: &generator), Float.random(in: -512...512, using: &generator),
            Float.random(in: -512...512, using: &generator))
    }

    /// Returns the largest difference between two colours' channels.
    ///
    /// - Parameters:
    ///   - first: One colour.
    ///   - second: The other.
    /// - Returns: The largest absolute difference of a channel.
    static func largestDifference(_ first: SIMD3<Float>, _ second: SIMD3<Float>) -> Float {
        (0..<3).map { abs(first[$0] - second[$0]) }.max() ?? 0
    }

    @Test("T14F.1: per-pixel coordinates and densities equal id's at the vertices")
    func perPixelMatchesId() {
        var generator = SeededGenerator(seed: 14_061)
        var checked = 0
        for surface in Self.surfaces {
            for _ in 0..<40 {
                let eye = Self.point(&generator)
                let forward = Self.point(&generator)
                guard forward.length > 1 else { continue }
                let axisForward = forward / forward.length
                let left = Vector3(-axisForward.y, axisForward.x, 0)
                guard left.length > 0.01 else { continue }
                let axis = Axis(
                    forward: axisForward, left: left / left.length,
                    up: axisForward.cross(left / left.length))
                let fog = FogVectors(
                    colour: [200, 100, 50, 255], distanceScale: 1 / (8 * 300), surface: surface,
                    orientation: .world(viewOrigin: eye), viewOrigin: eye, viewAxis: axis)
                for _ in 0..<25 {
                    let point = Self.point(&generator)
                    let id = fog.coordinates(of: point)
                    let pixel = fog.pixelCoordinates(fromLinear: fog.linearCoordinates(of: point))
                    #expect(abs(pixel.x - id.x) <= 1e-4 * max(1, abs(id.x)), "s at \(point)")
                    #expect(abs(pixel.y - id.y) <= 1e-4, "t at \(point)")
                    let density = FogTable.factor(s: pixel.x, t: pixel.y)
                    let idDensity = FogTable.factor(s: id.x, t: id.y)
                    // A coordinate within 10^-4 can only cross into the next of the table's 256 steps.
                    #expect(abs(density - idDensity) <= 0.07, "density at \(point)")
                    checked += 1
                }
            }
        }
        #expect(checked > 2_000)
    }

    @Test("T14F.2: a plain volume fogs as id's curve at every distance, viewer inside")
    func plainVolumeMatchesIdInside() {
        let distanceToOpaque: Float = 512
        let volume = FogVolume(
            bounds: Bounds(minimum: Vector3(repeating: -4_096), maximum: Vector3(repeating: 4_096)),
            colour: [1, 1, 1], distanceToOpaque: distanceToOpaque, glows: true)
        let fog = FogVectors(
            colour: [255, 255, 255, 255], distanceScale: 1 / (8 * distanceToOpaque), surface: nil,
            orientation: .world(viewOrigin: .zero), viewOrigin: .zero, viewAxis: .identity)
        // id's table steps at k/255 of the distance to opaque; sample just past each step.
        for step in 0...280 {
            let distance = (Float(step) + 0.25) / 255 * distanceToOpaque
            let point = Vector3(distance, 0, 0)
            let idDensity = FogTable.factor(s: fog.coordinates(of: point).x, t: fog.coordinates(of: point).y)
            let quantized = Float(min(step, 255)) / 255
            let opacity = FogVolumeMaths.opacity(of: quantized)
            #expect(abs(opacity - idDensity) <= 1e-6, "step \(step)")
            let depth = FogVolumeMaths.opticalDepth(from: .zero, to: point, through: [volume])
            #expect(abs(depth - distance / distanceToOpaque) <= 1e-5, "depth at step \(step)")
        }
    }

    @Test("T14F.2: a viewer above a fog's surface sees id's depth through it")
    func viewerAboveSurface() {
        let distanceToOpaque: Float = 256
        // The fog fills everything under z = 0; the viewer is 96 units above, looking down at 45 degrees.
        let surface = SIMD4<Float>(0, 0, -1, 0)
        let volume = FogVolume(
            bounds: Bounds(minimum: Vector3(-8_192, -8_192, -8_192), maximum: Vector3(8_192, 8_192, 0)),
            colour: [1, 1, 1], distanceToOpaque: distanceToOpaque, glows: true)
        let eye = Vector3(0, 0, 96)
        let down = Vector3(1, 0, -1) / Vector3(1, 0, -1).length
        let axis = Axis(forward: down, left: Vector3(0, 1, 0), up: down.cross(Vector3(0, 1, 0)))
        let fog = FogVectors(
            colour: [255, 255, 255, 255], distanceScale: 1 / (8 * distanceToOpaque), surface: surface,
            orientation: .world(viewOrigin: eye), viewOrigin: eye, viewAxis: axis)
        #expect(fog.isEyeOutside)
        for travelled in stride(from: Float(200), through: 600, by: 25) {
            let point = eye + down * travelled
            let coordinates = fog.coordinates(of: point)
            // id's s times its t fraction is the distance under the surface over 8 · the distance to opaque.
            let idDepth = (coordinates.x - 1 / 512) * 8 * (coordinates.y - 1 / 32) / (30 / 32)
            let depth = FogVolumeMaths.opticalDepth(from: eye, to: point, through: [volume])
            #expect(abs(depth - idDepth) <= 1e-3, "after \(travelled) units")
        }
    }

    @Test("One slice of one colour blends as id's fog pass; slices add front to back")
    func integration() {
        let colour: SIMD3<Float> = [0.8, 0.4, 0.2]
        let single = FogVolumeMaths.integrate([.init(opticalDepth: 0.36, colour: colour)])
        #expect(abs(single.transmittance - 0.4) <= 1e-6)
        #expect(Self.largestDifference(single.scattered, colour * 0.6) <= 1e-6)
        let split = FogVolumeMaths.integrate([
            .init(opticalDepth: 0.16, colour: colour), .init(opticalDepth: 0.2, colour: colour),
        ])
        #expect(abs(split.transmittance - single.transmittance) <= 1e-6)
        #expect(Self.largestDifference(split.scattered, single.scattered) <= 1e-6)
        let deep = FogVolumeMaths.integrate([.init(opticalDepth: 4, colour: colour)])
        #expect(deep.transmittance == 0)
    }

    @Test("The slab test measures the part of a segment inside a box")
    func lengthInside() {
        let box = Bounds(minimum: Vector3(0, 0, 0), maximum: Vector3(100, 100, 100))
        #expect(FogVolumeMaths.lengthInside(box, from: Vector3(-50, 50, 50), to: Vector3(150, 50, 50)) == 100)
        #expect(FogVolumeMaths.lengthInside(box, from: Vector3(-50, 50, 50), to: Vector3(-10, 50, 50)) == 0)
        #expect(FogVolumeMaths.lengthInside(box, from: Vector3(50, 50, 50), to: Vector3(50, 50, 80)) == 30)
        #expect(FogVolumeMaths.lengthInside(box, from: Vector3(50, 150, 50), to: Vector3(50, 150, 80)) == 0)
    }
}
