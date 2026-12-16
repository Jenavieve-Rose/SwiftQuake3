// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3Assets
public import Quake3Foundation

/// The tables that stage waves read, and the noise that `noise` waves read (`tr.sinTable` and its neighbours in
/// `R_Init`, `tr_init.c`; `R_NoiseInit`, `tr_noise.c`).
///
/// A wave is evaluated by looking up one of five 1,024-entry tables rather than by calling `sin`, so the GPU and
/// the Swift reference read the same numbers: ``StageMaths`` reads ``shared``, and the stage kernel reads a buffer
/// that holds ``packed``. The noise table is filled from the C library's `rand` after `srand(1001)`; the port uses
/// the generator of the C library id's Windows build linked, the one most players ran.
///
/// ```swift
/// let value = WaveTables.shared.sine[256]  // 1
/// ```
public struct WaveTables: Sendable {
    /// The number of entries in each wave table (`FUNCTABLE_SIZE`).
    public static let size = 1024

    /// The number of entries in the noise tables (`NOISE_SIZE`).
    public static let noiseSize = 256

    /// The tables, made once.
    public static let shared = WaveTables()

    /// One cycle of a sine wave over the table, ending at the start of the next.
    public let sine: [Float]

    /// One cycle of a square wave: 1 for the first half, −1 for the second.
    public let square: [Float]

    /// One cycle of a triangle wave: from 0 up to 1, down to −1 and back.
    public let triangle: [Float]

    /// One cycle of a sawtooth wave: from 0 up towards 1.
    public let sawtooth: [Float]

    /// One cycle of a falling sawtooth wave: from 1 down towards 0.
    public let inverseSawtooth: [Float]

    /// The noise values, each from −1 to 1 (`s_noise_table`).
    public let noise: [Float]

    /// The noise permutation, each from 0 to 255 (`s_noise_perm`).
    public let permutation: [Int32]

    /// Makes the tables as `R_Init` and `R_NoiseInit` did.
    init() {
        let size = Self.size
        sine = (0..<size).map { index in
            // DEG2RAD multiplies by M_PI, a double.
            Float(sin(Double(Float(index) * 360 / Float(size - 1)) * Double.pi / 180))
        }
        square = (0..<size).map { $0 < size / 2 ? 1 : -1 }
        sawtooth = (0..<size).map { Float($0) / Float(size) }
        inverseSawtooth = sawtooth.map { 1 - $0 }
        var triangle = [Float](repeating: 0, count: size)
        for index in 0..<size {
            if index < size / 4 {
                triangle[index] = Float(index) / Float(size / 4)
            } else if index < size / 2 {
                triangle[index] = 1 - triangle[index - size / 4]
            } else {
                triangle[index] = -triangle[index - size / 2]
            }
        }
        self.triangle = triangle
        var random = WindowsRandom(seed: 1001)
        var noise: [Float] = []
        var permutation: [Int32] = []
        for _ in 0..<Self.noiseSize {
            noise.append(Float(Double(Float(random.next()) / Float(WindowsRandom.maximum)) * 2 - 1))
            let byte = CConversion.truncated(Float(random.next()) / Float(WindowsRandom.maximum) * 255)
            permutation.append(Int32(UInt8(truncatingIfNeeded: byte)))
        }
        self.noise = noise
        self.permutation = permutation
    }

    /// Returns the table of a wave's function, or `nil` for noise and for no function (`TableForFunc`).
    ///
    /// - Parameter function: The function.
    /// - Returns: The table.
    public func table(for function: MaterialWave.Function?) -> [Float]? {
        switch function {
        case .sine: sine
        case .square: square
        case .triangle: triangle
        case .sawtooth: sawtooth
        case .inverseSawtooth: inverseSawtooth
        case .noise, nil: nil
        }
    }

    /// Returns a table by its number in the kernel's buffer.
    ///
    /// - Parameter number: 0 sine, 1 square, 2 triangle, 3 sawtooth or 4 inverse sawtooth; any other is the sine.
    /// - Returns: The table.
    func table(number: UInt32) -> [Float] {
        switch number {
        case 1: square
        case 2: triangle
        case 3: sawtooth
        case 4: inverseSawtooth
        default: sine
        }
    }

    /// Every table end to end, as the stage kernel reads them: sine, square, triangle, sawtooth, inverse sawtooth,
    /// the noise values, the permutation as whole numbers, then the fog's densities (``FogTable/values``);
    /// 5 × 1,024 + 3 × 256 numbers.
    public var packed: [Float] {
        sine + square + triangle + sawtooth + inverseSawtooth + noise + permutation.map { Float($0) } + FogTable.values
    }

    /// Returns the noise at a time, interpolated between the table's values (`R_NoiseGet4f(0, 0, 0, t)`).
    ///
    /// Waves sample the noise at the origin, where only time moves.
    ///
    /// - Parameter time: The time, in the wave's cycles.
    /// - Returns: The noise, from −1 to 1.
    public func noise(at time: Float) -> Float { spatialNoise(at: .zero, time: time) }

    /// Returns the noise at a point and a time, interpolated in four dimensions (`R_NoiseGet4f`, `tr_noise.c`).
    ///
    /// Each coordinate is split into its floor and the fraction above it; the sixteen table values round the point
    /// are blended along x, then y, then z, then time, each step in single precision as id's `LERP`. The
    /// `deformVertexes normal` deform samples it at each vertex.
    ///
    /// ```swift
    /// let sway = WaveTables.shared.spatialNoise(at: position * 0.98, time: seconds * frequency)
    /// ```
    ///
    /// - Parameters:
    ///   - point: The point.
    ///   - time: The time, in the wave's cycles.
    /// - Returns: The noise, from −1 to 1.
    public func spatialNoise(at point: Vector3, time: Float) -> Float {
        let whole = SIMD4(
            CConversion.truncated(point.x.rounded(.down)), CConversion.truncated(point.y.rounded(.down)),
            CConversion.truncated(point.z.rounded(.down)), CConversion.truncated(time.rounded(.down)))
        let fraction =
            SIMD4(point.x, point.y, point.z, time)
            - SIMD4(Float(whole.x), Float(whole.y), Float(whole.z), Float(whole.w))
        var values = SIMD2<Float>.zero
        for step in Int32(0)...1 {
            func value(_ x: Int32, _ y: Int32, _ z: Int32) -> Float {
                noiseValue(whole.x &+ x, whole.y &+ y, whole.z &+ z, whole.w &+ step)
            }
            let front = Self.lerp(
                Self.lerp(value(0, 0, 0), value(1, 0, 0), fraction.x),
                Self.lerp(value(0, 1, 0), value(1, 1, 0), fraction.x), fraction.y)
            let back = Self.lerp(
                Self.lerp(value(0, 0, 1), value(1, 0, 1), fraction.x),
                Self.lerp(value(0, 1, 1), value(1, 1, 1), fraction.x), fraction.y)
            values[Int(step)] = Self.lerp(front, back, fraction.z)
        }
        return Self.lerp(values[0], values[1], fraction.w)
    }

    /// Returns one value of the noise table (`GetNoiseValue`, `tr_noise.c`).
    ///
    /// The four whole coordinates chain through the permutation, time first.
    ///
    /// - Parameters:
    ///   - x: The whole part of x.
    ///   - y: The whole part of y.
    ///   - z: The whole part of z.
    ///   - time: The whole part of the time.
    /// - Returns: The value.
    private func noiseValue(_ x: Int32, _ y: Int32, _ z: Int32, _ time: Int32) -> Float {
        let mask = Int32(Self.noiseSize - 1)
        func value(_ index: Int32) -> Int32 { permutation[Int(index & mask)] }
        return noise[Int(value(x &+ value(y &+ value(z &+ value(time)))))]
    }

    /// Returns `a` moved towards `b` by `w`, as id's `LERP` in single precision.
    ///
    /// - Parameters:
    ///   - a: The value at 0.
    ///   - b: The value at 1.
    ///   - w: How far to move, 0 to 1.
    /// - Returns: `a × (1 − w) + b × w`.
    static func lerp(_ a: Float, _ b: Float, _ w: Float) -> Float { a * (1 - w) + b * w }
}

/// The generator of `rand` in the C library of id's Windows build: a linear congruence, 15 bits a number.
///
/// ```swift
/// var random = WindowsRandom(seed: 1001)
/// let first = random.next()
/// ```
struct WindowsRandom {
    /// The largest number ``next()`` returns (`RAND_MAX`).
    static let maximum: Int32 = 0x7FFF

    /// The generator's state.
    private var state: UInt32

    /// Creates a generator (`srand`).
    ///
    /// - Parameter seed: The seed.
    init(seed: UInt32) { state = seed }

    /// Returns the next number (`rand`).
    ///
    /// - Returns: A number from 0 to ``maximum``.
    mutating func next() -> Int32 {
        state = state &* 214_013 &+ 2_531_011
        return Int32((state >> 16) & 0x7FFF)
    }
}
