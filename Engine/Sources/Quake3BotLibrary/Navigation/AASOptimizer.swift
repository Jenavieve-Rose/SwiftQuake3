// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_optimize.c

import Quake3Foundation

/// The geometry an optimised area awareness file keeps: only ladder faces, with their edges and vertexes
/// (`optimized_t`).
///
/// ``AASWorld/optimize(engine:)`` fills it area by area. Each of the three `…Numbers` tables gives the new
/// number of an old vertex, edge or face, 0 for one not kept yet; as in id's code, vertex 0 of the new file
/// counts as not kept, so the first vertex kept is copied again each time an edge uses it.
///
/// ```swift
/// var optimized = AASOptimizedGeometry(file: file)
/// optimized.keepArea(1, of: file)
/// ```
struct AASOptimizedGeometry {
    /// The vertexes kept.
    var vertexes: [Vector3] = []

    /// The edges kept, the dummy first.
    var edges = [AASEdge(start: 0, end: 0)]

    /// The kept faces' edges, signed as before.
    var edgeIndex: [Int32] = []

    /// The faces kept, the dummy first.
    var faces = [AASFace(plane: 0, flags: [], edgeCount: 0, firstEdge: 0, frontArea: 0, backArea: 0)]

    /// The areas' kept faces, signed as before.
    var faceIndex: [Int32] = []

    /// Every area, with only its kept faces; area 0 cleared.
    var areas: [AASArea]

    /// The new number of each old vertex, or 0.
    var vertexNumbers: [Int32]

    /// The new number of each old edge, or 0.
    var edgeNumbers: [Int32]

    /// The new number of each old face, or 0.
    var faceNumbers: [Int32]

    /// Creates the empty geometry for a file's sizes (`AAS_OptimizeAlloc`).
    ///
    /// - Parameter file: The file being optimised.
    init(file: AASFile) {
        let cleared = AASArea(number: 0, faceCount: 0, firstFace: 0, mins: .zero, maxs: .zero, center: .zero)
        areas = Array(repeating: cleared, count: file.areas.count)
        vertexNumbers = Array(repeating: 0, count: file.vertexes.count)
        edgeNumbers = Array(repeating: 0, count: file.edges.count)
        faceNumbers = Array(repeating: 0, count: file.faces.count)
    }

    /// Keeps an area with its ladder faces (`AAS_OptimizeArea`).
    ///
    /// - Parameters:
    ///   - area: The area's number.
    ///   - file: The file being optimised.
    mutating func keepArea(_ area: Int, of file: AASFile) {
        var kept = file.areas[area]
        kept.faceCount = 0
        kept.firstFace = Int32(faceIndex.count)
        for offset in 0..<max(0, file.areas[area].faceCount) {
            let face = keepFace(file.faceIndex[Int(file.areas[area].firstFace + offset)], of: file)
            if face != 0 {
                faceIndex.append(face)
                kept.faceCount += 1
            }
        }
        areas[area] = kept
    }

    /// Keeps a face if it is a ladder face; returns its new number with the old sign, or 0 (`AAS_OptimizeFace`).
    ///
    /// - Parameters:
    ///   - signed: The face's number, negative for its back.
    ///   - file: The file being optimised.
    /// - Returns: The new number, or 0.
    private mutating func keepFace(_ signed: Int32, of file: AASFile) -> Int32 {
        let old = Int(abs(signed))
        let face = file.faces[old]
        if !face.flags.contains(.ladder) { return 0 }
        var number = faceNumbers[old]
        if number == 0 {
            var kept = face
            kept.edgeCount = 0
            kept.firstEdge = Int32(edgeIndex.count)
            for offset in 0..<max(0, face.edgeCount) {
                let edge = keepEdge(file.edgeIndex[Int(face.firstEdge + offset)], of: file)
                if edge != 0 {
                    edgeIndex.append(edge)
                    kept.edgeCount += 1
                }
            }
            number = Int32(faces.count)
            faceNumbers[old] = number
            faces.append(kept)
        }
        return signed > 0 ? number : -number
    }

    /// Keeps an edge with its vertexes; returns its new number with the old sign (`AAS_OptimizeEdge`).
    ///
    /// - Parameters:
    ///   - signed: The edge's number, negative when reversed.
    ///   - file: The file being optimised.
    /// - Returns: The new number.
    private mutating func keepEdge(_ signed: Int32, of file: AASFile) -> Int32 {
        let old = Int(abs(signed))
        var number = edgeNumbers[old]
        if number == 0 {
            let edge = file.edges[old]
            let start = keepVertex(edge.start, of: file)
            let end = keepVertex(edge.end, of: file)
            number = Int32(edges.count)
            edgeNumbers[old] = number
            edges.append(AASEdge(start: start, end: end))
        }
        return signed > 0 ? number : -number
    }

    /// Keeps a vertex unless it was kept with a number other than 0; returns its new number
    /// (`AAS_OptimizeEdge`).
    ///
    /// - Parameters:
    ///   - vertex: The old vertex's number.
    ///   - file: The file being optimised.
    /// - Returns: The new number.
    private mutating func keepVertex(_ vertex: Int32, of file: AASFile) -> Int32 {
        if vertexNumbers[Int(vertex)] != 0 { return vertexNumbers[Int(vertex)] }
        vertexes.append(file.vertexes[Int(vertex)])
        vertexNumbers[Int(vertex)] = Int32(vertexes.count - 1)
        return Int32(vertexes.count - 1)
    }
}

extension AASWorld {
    /// Drops every face but the ladder faces, with the edges and vertexes they don't need, and renumbers the
    /// reachabilities' faces and edges (`AAS_Optimize`).
    ///
    /// Elevator, jump pad and bobbing platform reachabilities keep their face and edge numbers, which hold other
    /// values. A face or edge that wasn't kept becomes 0.
    ///
    /// - Parameter engine: Where the message is printed.
    mutating func optimize(engine: some BotLibraryImport) {
        var optimized = AASOptimizedGeometry(file: file)
        for area in 1..<max(1, file.areas.count) { optimized.keepArea(area, of: file) }
        let coded: Set<Int32> = [
            AASTravel.elevator.rawValue, AASTravel.jumpPad.rawValue, AASTravel.functionBob.rawValue,
        ]
        for index in file.reachabilities.indices {
            var reachability = file.reachabilities[index]
            if coded.contains(reachability.travelType & AASTravel.mask) { continue }
            reachability.face = Self.renumbered(reachability.face, in: optimized.faceNumbers)
            reachability.edge = Self.renumbered(reachability.edge, in: optimized.edgeNumbers)
            file.reachabilities[index] = reachability
        }
        file.vertexes = optimized.vertexes
        file.edges = optimized.edges
        file.edgeIndex = optimized.edgeIndex
        file.faces = optimized.faces
        file.faceIndex = optimized.faceIndex
        file.areas = optimized.areas
        engine.print(.message, "AAS data optimized.\n")
    }

    /// Returns a signed face or edge number's new number with its sign, 0 when it wasn't kept.
    ///
    /// - Parameters:
    ///   - signed: The old number, negative for a back side or a reversed edge.
    ///   - numbers: The new number of each old one.
    /// - Returns: The new number.
    private static func renumbered(_ signed: Int32, in numbers: [Int32]) -> Int32 {
        let old = Int(signed.magnitude)
        let number = numbers.indices.contains(old) ? numbers[old] : 0
        return signed < 0 ? -number : number
    }
}
