// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_aas.h (`aas_trace_t`), botlib/be_aas_sample.c (`AAS_TraceClientBBox`, `AAS_TraceAreas`)

public import Quake3Foundation

/// Where a player's box moving through the areas stops (`aas_trace_t`, `be_aas.h`).
///
/// ``AASWorld/traceClientBox(from:to:presence:passEntity:engine:)`` makes one. A box stops at solid, at an area
/// that has none of the ways of being present it moves in, or at an entity linked into an area it passes through.
///
/// ```swift
/// let trace = world.traceClientBox(from: start, to: end, presence: .normal, passEntity: -1, engine: engine)
/// if trace.fraction < 1, let face = world.endFace(of: trace) { land(on: face) }
/// ```
public struct AASTrace: Sendable, Equatable {
    /// A Boolean value that indicates whether the box started where it can't be (`startsolid`).
    public var startsInSolid = false

    /// How far the box got, from 0 at the start to 1 at the end (`fraction`).
    public var fraction: Float = 0

    /// Where the box stopped, an eighth of a unit back from what it hit (`endpos`).
    public var endPosition = Vector3.zero

    /// The entity the box hit, or 0 (`ent`).
    public var entity: Int32 = 0

    /// The last area the box was in before it stopped (`lastarea`).
    public var lastArea: Int32 = 0

    /// The area the box could not enter, or 0 for solid or nothing (`area`).
    public var area: Int32 = 0

    /// The number of the plane it hit, the one facing the start (`planenum`).
    public var plane: Int32 = 0
}

extension AASWorld {
    /// The most pieces of a line the traces keep waiting to be tested (`tracestack[127]`).
    private static let stackCapacity = 127

    /// A piece of a line waiting to be tested against a node (`aas_tracestack_t`).
    private struct Piece {
        /// Where the piece starts.
        var start: Vector3

        /// Where the piece ends.
        var end: Vector3

        /// The plane the piece's start lies on, 0 for the line's own start.
        var plane: Int32

        /// The node, area (negative) or solid (0) the piece is in.
        var node: Int32
    }

    /// Returns where a player's box moving in a straight line through the areas stops (`AAS_TraceClientBBox`).
    ///
    /// The line goes down the tree, split where it crosses a node's plane with the split point an eighth of a unit
    /// to the near side, the part near the start tested first. A part that reaches solid, or an area without
    /// `presence`, ends the trace there, backed off an eighth of a unit; with `passEntity` 0 or more, the entities
    /// linked into each area passed through are tested too (``entityCollision(_:from:mins:maxs:to:contentMask:trace:engine:)``).
    /// Running out of the 127 places for parts prints an error and gives the trace so far, as id's did.
    ///
    /// - Parameters:
    ///   - start: Where the box's origin starts.
    ///   - end: Where it would end if nothing is in the way.
    ///   - presence: The ways of being present the box moves in.
    ///   - passEntity: The entity the trace ignores; a number below 0 ignores the entities altogether.
    ///   - engine: Where errors are printed, and what traces the box against entities.
    /// - Returns: The trace: all zeros when no file is loaded.
    public func traceClientBox(
        from start: Vector3, to end: Vector3, presence: AASPresence, passEntity: Int32, engine: some BotLibraryImport
    ) -> AASTrace {
        var trace = AASTrace()
        guard isLoaded else { return trace }
        var stack = [Piece(start: start, end: end, plane: 0, node: 1)]
        while let piece = stack.popLast() {
            if piece.node < 0 {
                let area = -piece.node
                if file.areaSettings[Int(area)].presence.isDisjoint(with: presence) {
                    return stopped(at: piece, from: start, to: end, area: area, lastArea: trace.lastArea)
                }
                if passEntity >= 0,
                    var hit = areaEntityCollision(
                        area, from: piece.start, to: piece.end, presence: presence, passEntity: passEntity,
                        engine: engine)
                {
                    hit.lastArea = trace.lastArea
                    if !hit.startsInSolid { hit.fraction = (hit.endPosition - start).length / (end - start).length }
                    return hit
                }
                trace.lastArea = area
                continue
            }
            if piece.node == 0 { return stopped(at: piece, from: start, to: end, area: 0, lastArea: trace.lastArea) }
            let node = file.nodes[Int(piece.node)]
            let plane = file.planes[Int(node.plane)]
            var front = piece.start.dot(plane.normal) - plane.distance
            let back = piece.end.dot(plane.normal) - plane.distance
            if front >= 0 && back >= 0 {
                stack.append(Piece(start: piece.start, end: piece.end, plane: piece.plane, node: node.front))
            } else if front < 0 && back < 0 {
                stack.append(Piece(start: piece.start, end: piece.end, plane: piece.plane, node: node.back))
            } else {
                if front == back { front -= 0.001 }
                // TRACEPLANE_EPSILON is a double, so id's division is in double.
                let epsilon = front < 0 ? 0.125 : -0.125
                var fraction = Float((Double(front) + epsilon) / Double(front - back))
                if fraction < 0 { fraction = 0.001 } else if fraction > 1 { fraction = 0.999 }
                let middle = piece.start + (piece.end - piece.start) * fraction
                let isBack = front < 0
                stack.append(Piece(start: middle, end: piece.end, plane: node.plane, node: node.child(back: !isBack)))
                if stack.count >= Self.stackCapacity { return overflow("AAS_TraceBoundingBox", trace, engine) }
                stack.append(Piece(start: piece.start, end: middle, plane: piece.plane, node: node.child(back: isBack)))
            }
            if stack.count >= Self.stackCapacity { return overflow("AAS_TraceBoundingBox", trace, engine) }
        }
        trace.fraction = 1
        trace.endPosition = end
        trace.entity = 0
        trace.area = 0
        trace.plane = 0
        return trace
    }

    /// Returns a trace that stopped at a piece's start: in solid, or at an area it can't enter.
    ///
    /// At the line's own start the trace is in solid with fraction 0. Elsewhere the fraction is the distance
    /// gone over the line's length and the end is backed off an eighth of a unit along the line. The plane is
    /// the one facing the start.
    ///
    /// - Parameters:
    ///   - piece: The piece that stopped.
    ///   - start: The line's start.
    ///   - end: The line's end.
    ///   - area: The area it couldn't enter, or 0 for solid.
    ///   - lastArea: The last area the trace passed through.
    /// - Returns: The trace.
    private func stopped(
        at piece: Piece, from start: Vector3, to end: Vector3, area: Int32, lastArea: Int32
    ) -> AASTrace {
        var trace = AASTrace(lastArea: lastArea)
        var direction = Vector3.zero
        var position = piece.start
        if piece.start == start {
            trace.startsInSolid = true
            trace.fraction = 0
        } else {
            direction = end - start
            let gone = (piece.start - start).length
            trace.fraction = gone / direction.normalize()
            // VectorMA with -0.125, a double.
            for axis in 0..<3 { position[axis] = Float(Double(position[axis]) + Double(direction[axis]) * -0.125) }
        }
        trace.endPosition = position
        trace.area = area
        trace.plane = piece.plane
        if direction.dot(file.planes[Int(trace.plane)].normal) > 0 { trace.plane ^= 1 }
        return trace
    }

    /// Prints that a trace's parts overflowed and gives the trace so far.
    ///
    /// - Parameters:
    ///   - name: The function's name in id's message.
    ///   - trace: The trace so far.
    ///   - engine: Where the error is printed.
    /// - Returns: `trace`.
    private func overflow(_ name: String, _ trace: AASTrace, _ engine: some BotLibraryImport) -> AASTrace {
        engine.print(.error, "\(name): stack overflow\n")
        return trace
    }

    /// Returns the areas a line passes through, in order, with the point where it enters each (`AAS_TraceAreas`).
    ///
    /// The line is split at the planes it crosses with no epsilon. Solid is passed over.
    ///
    /// ```swift
    /// for (area, point) in world.traceAreas(from: start, to: end, maximum: 32, engine: engine) { mark(area, point) }
    /// ```
    ///
    /// - Parameters:
    ///   - start: The line's start.
    ///   - end: The line's end.
    ///   - maximum: The most areas wanted.
    ///   - engine: Where a stack overflow is printed.
    /// - Returns: The areas and their entry points, none when no file is loaded.
    public func traceAreas(
        from start: Vector3, to end: Vector3, maximum: Int, engine: some BotLibraryImport
    ) -> [(area: Int32, point: Vector3)] {
        var areas: [(area: Int32, point: Vector3)] = []
        guard isLoaded else { return areas }
        var stack = [Piece(start: start, end: end, plane: 0, node: 1)]
        while let piece = stack.popLast() {
            if piece.node < 0 {
                areas.append((-piece.node, piece.start))
                if areas.count >= maximum { return areas }
                continue
            }
            if piece.node == 0 { continue }
            let node = file.nodes[Int(piece.node)]
            let plane = file.planes[Int(node.plane)]
            let front = piece.start.dot(plane.normal) - plane.distance
            let back = piece.end.dot(plane.normal) - plane.distance
            if front > 0 && back > 0 {
                stack.append(Piece(start: piece.start, end: piece.end, plane: piece.plane, node: node.front))
            } else if front <= 0 && back <= 0 {
                stack.append(Piece(start: piece.start, end: piece.end, plane: piece.plane, node: node.back))
            } else {
                var fraction = front / (front - back)
                if fraction < 0 { fraction = 0 } else if fraction > 1 { fraction = 1 }
                let middle = piece.start + (piece.end - piece.start) * fraction
                let isBack = front < 0
                stack.append(Piece(start: middle, end: piece.end, plane: node.plane, node: node.child(back: !isBack)))
                if stack.count >= Self.stackCapacity { return overflowed(areas, engine) }
                stack.append(Piece(start: piece.start, end: middle, plane: piece.plane, node: node.child(back: isBack)))
            }
            if stack.count >= Self.stackCapacity { return overflowed(areas, engine) }
        }
        return areas
    }

    /// Prints that the area trace's parts overflowed and gives the areas so far.
    ///
    /// - Parameters:
    ///   - areas: The areas so far.
    ///   - engine: Where the error is printed.
    /// - Returns: `areas`.
    private func overflowed(
        _ areas: [(area: Int32, point: Vector3)], _ engine: some BotLibraryImport
    ) -> [(area: Int32, point: Vector3)] {
        engine.print(.error, "AAS_TraceAreas: stack overflow\n")
        return areas
    }
}
