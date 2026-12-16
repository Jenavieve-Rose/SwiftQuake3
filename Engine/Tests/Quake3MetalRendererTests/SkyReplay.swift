// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3MetalRenderer

/// The port's sky maths, run by the steps of `assets-sky.txt` and written as the rows `Reference/id/assets_sky.c`
/// writes for id's `tr_sky.c`.
///
/// Files, materials, vertices and triangles are a ``DeformReplay``'s. `skyview` sets the viewer's origin and far
/// distance; `sky` clips the triangles with ``SkyMaths`` and writes the bounds, the far box's strips and the cloud
/// layer; `cloudtable` writes a side of a sky's cloud coordinates.
///
/// ```swift
/// var replay = try SkyReplay(trace)
/// for step in trace.steps { #expect(try replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct SkyReplay {
    /// The replay that holds the files, materials, vertices and triangles.
    private var deforms: DeformReplay

    /// The viewer's origin.
    private var origin = Vector3.zero

    /// The view's far distance.
    private var farDistance: Float = 0

    /// Creates a replay whose files are those of a trace's `loose` steps.
    ///
    /// - Parameter trace: The trace.
    /// - Throws: The file system's error when a file can't be made.
    init(_ trace: ReferenceTrace) throws { deforms = try DeformReplay(trace) }

    /// Runs one step.
    ///
    /// - Parameter step: A step of the trace.
    /// - Returns: The rows, in the form of id's.
    /// - Throws: `EngineError` from the registry.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "skyview":
            origin = Vector3(
                StageReplay.float(step.field(0)), StageReplay.float(step.field(1)), StageReplay.float(step.field(2)))
            farDistance = StageReplay.float(step.field(3))
            return []
        case "sky":
            let (material, printed) = try find(step.field(0))
            return printed + rows(of: material)
        case "cloudtable":
            let (material, printed) = try find(step.field(0))
            let table = SkyMaths.cloudCoordinates(height: material.sky?.cloudHeight ?? 0)[step.number(1)]
            return printed
                + table.enumerated().map { number, coordinates in
                    ["cloud", "\(number) \(Self.bits(coordinates.x)) \(Self.bits(coordinates.y))"]
                }
        default:
            return try deforms.run(step)
        }
    }

    /// Returns a material by name, and what finding it printed.
    ///
    /// - Parameter name: The material's name.
    /// - Returns: The material, and the `print` rows.
    /// - Throws: `EngineError` from the registry.
    private mutating func find(_ name: String) throws -> (Material, [[String]]) {
        guard var registry = deforms.stages.materials.registry else { throw EngineError.fatal("No materials") }
        defer { deforms.stages.materials.registry = registry }
        let handle = try registry.find(name, lightmap: .none, mipmapsRawImage: true)
        return (registry[handle], MaterialReplay.printed(registry.takeNotices()))
    }

    /// Returns the rows of a `sky` step: each side's bounds, the far box's strips and the cloud layer.
    ///
    /// - Parameter material: The sky's material.
    /// - Returns: The rows.
    private func rows(of material: Material) -> [[String]] {
        let points = deforms.indexes.map { deforms.stages.vertices[Int($0)].point - origin }
        let bounds = SkyMaths.bounds(of: points)
        var rows = (0..<6).map { side in
            let low = bounds.minimums[side]
            let high = bounds.maximums[side]
            return [
                "skybounds",
                "\(side) \(Self.bits(low.x)) \(Self.bits(low.y)) \(Self.bits(high.x)) \(Self.bits(high.y))",
            ]
        }
        if let registry = deforms.stages.materials.registry, let box = material.sky?.outerBox, let first = box.first,
            first != registry.textures.builtIn.defaultTexture
        {
            for side in SkyMaths.boxSides(bounds, farDistance: farDistance) {
                rows.append(["skyside", registry.textures[box[SkyMaths.imageOrder[side.squares.side]]].name])
                rows += Self.strips(side)
            }
        }
        let clouds: SkyMaths.Clouds
        if let height = material.sky?.cloudHeight, height != 0 {
            clouds = SkyMaths.clouds(
                bounds, farDistance: farDistance, coordinates: SkyMaths.cloudCoordinates(height: height),
                stageCount: material.stages.count)
        } else {
            clouds = SkyMaths.Clouds()
        }
        rows.append(["clouds", "\(clouds.points.count) \(clouds.indexes.count)"])
        for (number, point) in clouds.points.enumerated() {
            let world = point + origin
            let coordinates = clouds.coordinates[number]
            let fields = [world.x, world.y, world.z, coordinates.x, coordinates.y].map(Self.bits)
            rows.append(["point", ([String(number)] + fields).joined(separator: " ")])
        }
        for start in stride(from: 0, to: clouds.indexes.count - 2, by: 3) {
            rows.append(["index", "\(clouds.indexes[start]) \(clouds.indexes[start + 1]) \(clouds.indexes[start + 2])"])
        }
        return rows
    }

    /// Returns a side's strips as id's `DrawSkySide` drew them: each row of squares, the row's points then the
    /// next row's, column by column.
    ///
    /// - Parameter side: The side.
    /// - Returns: A `skypoint` row for each point of each strip, then a `strip` row with its count.
    private static func strips(_ side: SkyMaths.BoxSide) -> [[String]] {
        let width = side.squares.maximum.x - side.squares.minimum.x + 1
        let height = side.squares.maximum.y - side.squares.minimum.y + 1
        var rows: [[String]] = []
        for row in 0..<height - 1 {
            var number = 0
            for column in 0..<width {
                for index in [row * width + column, (row + 1) * width + column] {
                    let point = side.points[index]
                    let coordinates = side.coordinates[index]
                    let fields = [point.x, point.y, point.z, coordinates.x, coordinates.y].map(bits)
                    rows.append(["skypoint", ([String(number)] + fields).joined(separator: " ")])
                    number += 1
                }
            }
            rows.append(["strip", String(number)])
        }
        return rows
    }

    /// Returns a float's bits as eight hexadecimal digits, as `%08x` writes them.
    ///
    /// - Parameter value: The float.
    /// - Returns: The digits.
    static func bits(_ value: Float) -> String { value.bitPattern.eightHexadecimalDigits }
}
