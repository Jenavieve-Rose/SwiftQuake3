// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

/// T1.5: the port's math against `math.txt`, bit for bit, over 1,000 inputs for each function.
///
/// The inputs are not stored. `Reference/id/math.c` draws them from id's own `Q_rand`, seeded for each
/// function, and these tests draw the same ones from the port's generator, whose own rows are checked first.
/// A row is the results' 32-bit patterns in hexadecimal, so a difference in the last bit fails.
@Suite("Math against id's code", .tags(.parity))
struct QuakeMathTraceTests {
    /// The sections of `math.txt` after the direction table, in order; a section's seed is its position from 1.
    private static let functions = [
        "random", "angleVectors", "anglesToAxis", "vectorToAngles", "vector", "perpendicular", "rotate", "plane",
        "angle", "byteDirection", "reciprocalRoot",
    ]

    @Test("The table of byte directions has id's 162 vectors")
    func byteDirectionTable() throws {
        let expected = try Self.rows(of: "byteDirections")
        #expect(expected.count == 162)
        #expect(ByteDirection.table.map { Row($0).text } == expected)
    }

    @Test("Every function gives id's bits for id's inputs", arguments: functions)
    func functionMatchesReference(name: String) throws {
        let expected = try Self.rows(of: name)
        #expect(expected.count == 1000)
        let position = try #require(Self.functions.firstIndex(of: name))
        var inputs = TraceInputs(random: QuakeRandom(seed: Int32(position + 1)))
        var mismatches = 0
        for (index, row) in expected.enumerated() {
            let actual = Self.row(of: name, inputs: &inputs).text
            if actual != row {
                mismatches += 1
                if mismatches <= 3 { Issue.record("\(name) row \(index): \(actual) is not id's \(row)") }
            }
        }
        #expect(mismatches == 0)
    }

    /// Returns one section of `math.txt`.
    ///
    /// - Parameter section: The section's name, which follows `# ` in the file.
    /// - Returns: The section's rows.
    /// - Throws: The file system's error when the fixture can't be read.
    private static func rows(of section: String) throws -> [String] {
        let lines = try ReferenceTrace.lines(ofFixture: "math.txt")
        let start = try #require(lines.firstIndex(of: "# \(section)"[...])) + 1
        return lines[start...].prefix { !$0.hasPrefix("#") }.map(String.init)
    }

    /// Draws one row's inputs, runs the named function and returns its results.
    ///
    /// - Parameters:
    ///   - name: One of ``functions``.
    ///   - inputs: The generator of inputs, which advances exactly as id's does.
    /// - Returns: The results in the order `Reference/id/math.c` writes them.
    private static func row(of name: String, inputs: inout TraceInputs) -> Row {
        switch name {
        case "random":
            Row(inputs.random.next(), inputs.random.nextUnit(), inputs.random.nextSigned())
        case "angleVectors": angleVectorsRow(inputs.angles())
        case "anglesToAxis": axisRow(Axis(inputs.angles()))
        case "vectorToAngles": anglesRow(Angles(direction: inputs.point()))
        case "vector": vectorRow(inputs.point(), inputs.point())
        case "perpendicular": perpendicularRow(inputs.direction())
        case "rotate": rotateRow(inputs.direction(), inputs.point(), inputs.degrees())
        case "plane": planeRow(inputs.point(), inputs.point(), inputs.point(), distance: inputs.coordinate())
        case "angle": angleRow(inputs.degrees(), inputs.degrees(), fraction: inputs.random.nextUnit())
        case "byteDirection": Row(Int32(ByteDirection.index(nearest: inputs.direction())))
        default: Row(abs(inputs.coordinate()).approximateReciprocalSquareRoot)
        }
    }

    /// Returns the `angleVectors` results for one set of angles.
    ///
    /// - Parameter angles: The input.
    /// - Returns: Forward, right and up.
    private static func angleVectorsRow(_ angles: Angles) -> Row {
        let vectors = angles.vectors
        return Row(vectors.forward, vectors.right, vectors.up)
    }

    /// Returns an axis as a row.
    ///
    /// - Parameter axis: The result to write.
    /// - Returns: The nine components.
    private static func axisRow(_ axis: Axis) -> Row { Row(axis.forward, axis.left, axis.up) }

    /// Returns angles as a row.
    ///
    /// - Parameter angles: The result to write.
    /// - Returns: Pitch, yaw and roll.
    private static func anglesRow(_ angles: Angles) -> Row { Row(angles.pitch, angles.yaw, angles.roll) }

    /// Returns the `vector` results for two points.
    ///
    /// - Parameters:
    ///   - first: The first point, which is also normalized.
    ///   - second: The second point, which is also normalized the fast way.
    /// - Returns: Dot, cross, distance, length, and the two normalized vectors.
    private static func vectorRow(_ first: Vector3, _ second: Vector3) -> Row {
        var normalized = first
        let length = normalized.normalize()
        return Row(
            first.dot(second), first.cross(second), first.distance(to: second), length, normalized,
            second.approximatelyNormalized
        )
    }

    /// Returns the `perpendicular` results for a direction.
    ///
    /// - Parameter direction: A unit vector.
    /// - Returns: The perpendicular, then right and up.
    private static func perpendicularRow(_ direction: Vector3) -> Row {
        let pair = direction.perpendicularPair
        return Row(direction.perpendicular, pair.right, pair.up)
    }

    /// Returns the `rotate` results.
    ///
    /// - Parameters:
    ///   - direction: The unit vector to turn about, and the normal to project along.
    ///   - point: The point to move.
    ///   - degrees: The angle to turn by.
    /// - Returns: The turned point, then the projected one.
    private static func rotateRow(_ direction: Vector3, _ point: Vector3, _ degrees: Float) -> Row {
        Row(point.rotated(about: direction, degrees: degrees), point.projected(ontoPlaneWithNormal: direction))
    }

    /// Returns the `plane` results for three points.
    ///
    /// - Parameters:
    ///   - first: The first point of the plane and of the box.
    ///   - second: The second point of the plane and of the box.
    ///   - third: The last point of the plane.
    ///   - distance: The distance of the planes tested after the first.
    /// - Returns: The plane, its sign bits, the box, its radius and the box's side of five planes.
    private static func planeRow(_ first: Vector3, _ second: Vector3, _ third: Vector3, distance: Float) -> Row {
        guard let plane = Plane(through: first, second, third) else { return Row() }
        let box = Bounds(containing: [first, second])
        let planes =
            [plane, Plane(normal: plane.normal, distance: distance)]
            + [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)].map { Plane(normal: $0, distance: distance) }
        var row = Row(
            plane.normal, plane.distance, Int32(plane.signBits), box.minimum, box.maximum, box.radius
        )
        for plane in planes { row.append(Int32(plane.sides(of: box).rawValue)) }
        return row
    }

    /// Returns the `angle` results.
    ///
    /// - Parameters:
    ///   - from: The first angle in degrees.
    ///   - to: The second angle in degrees.
    ///   - fraction: How far to blend from the first to the second.
    /// - Returns: The results of id's eight angle functions and macros.
    private static func angleRow(_ from: Float, _ to: Float, fraction: Float) -> Row {
        let short = QuakeAngle.short(from)
        return Row(
            QuakeAngle.interpolate(from: from, to: to, fraction: fraction), QuakeAngle.subtract(from, to),
            QuakeAngle.quantized(from), QuakeAngle.quantized(from), QuakeAngle.normalized180(from),
            QuakeAngle.delta(from, to), Int32(short), QuakeAngle.degrees(short: short)
        )
    }
}
