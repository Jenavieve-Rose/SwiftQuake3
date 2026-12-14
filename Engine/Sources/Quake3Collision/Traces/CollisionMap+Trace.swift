// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension CollisionMap {
    /// Moves a point, a box or a capsule until something stops it (`CM_BoxTrace` and `CM_TransformedBoxTrace`,
    /// `cm_trace.c`).
    ///
    /// The result depends only on the map and the query. A box moves through a turned model without being turned
    /// itself, so it can hit an edge a little early or late, as for id. A capsule is turned with it.
    ///
    /// ```swift
    /// let query = TraceQuery(start: muzzle, end: muzzle + forward * 8192, mask: [.solid, .body, .corpse])
    /// let impact = map.trace(query, using: &workspace).endPosition
    /// ```
    ///
    /// - Parameters:
    ///   - query: What moves, what it moves through and what stops it. A part of a map must be this map's.
    ///   - workspace: Scratch memory, which takes room for the map the first time.
    /// - Returns: How far the thing got and what stopped it.
    public func trace(_ query: TraceQuery, using workspace: inout TraceWorkspace) -> TraceResult {
        workspace.begin(self)
        guard let placement = query.placement else {
            var volume = MovingVolume(query, start: query.start, end: query.end, box: query.box)
            run(&volume, in: query.model, using: &workspace)
            if volume.result.fraction != 1 {
                volume.result.endPosition = query.start + volume.result.fraction * (query.end - query.start)
            }
            return volume.result
        }
        // The way is turned instead of the model.
        let (box, centre) = query.box.centred
        let rotation = placement.rotation(of: query.model)
        var capsule = CapsuleShape(filling: box.maximum)
        var start = query.start + centre - placement.origin
        var end = query.end + centre - placement.origin
        if let rotation {
            start = rotation.components(of: start)
            end = rotation.components(of: end)
            capsule.rotate(by: rotation)
        }
        var volume = MovingVolume(query, start: start, end: end, box: box, capsule: capsule)
        run(&volume, in: query.model, using: &workspace)
        var result = volume.result
        if let rotation, let plane = result.plane, result.fraction != 1 {
            result.plane = Plane(
                normal: rotation.transposed.components(of: plane.normal), distance: plane.distance)
        }
        // Not the end itself even when nothing is hit, because this sum can differ from it in the last bit.
        result.endPosition = query.start + result.fraction * (query.end - query.start)
        return result
    }

    /// Moves a volume through a model (the second half of `CM_Trace`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume, which notes what it hits.
    ///   - model: The model.
    ///   - workspace: Scratch memory.
    private func run(_ volume: inout MovingVolume, in model: ClipModel, using workspace: inout TraceWorkspace) {
        switch model {
        case .world:
            if volume.isMoving {
                let way = TreeWay(child: .node(0), start: volume.start, end: volume.end, from: 0, to: 1)
                traceTree(&volume, along: way, using: &workspace)
            } else {
                testPosition(of: &volume, using: &workspace)
            }
        case .submodel(let part):
            let leaf = submodels[part.index].leaf
            if volume.isMoving {
                trace(&volume, through: leaf, using: &workspace)
            } else {
                testPosition(of: &volume, in: leaf, using: &workspace)
            }
        case .box(let bounds): volume.run(against: bounds)
        case .capsule(let bounds): volume.run(againstCapsuleIn: bounds)
        }
    }

    /// Tests whether a volume that stands still is inside something (`CM_PositionTest`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - workspace: Scratch memory.
    private func testPosition(of volume: inout MovingVolume, using workspace: inout TraceWorkspace) {
        let box = Bounds(
            minimum: volume.start + volume.box.minimum - 1, maximum: volume.start + volume.box.maximum + 1)
        findLeafs(touching: box, into: &workspace.leafs)
        for entry in 0..<workspace.leafs.leafs.count {
            testPosition(of: &volume, in: leafs[workspace.leafs.leafs[entry]], using: &workspace)
            if volume.result.isAllSolid { return }
        }
    }

    /// Tests whether a volume is inside something in a leaf (`CM_TestInLeaf`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - leaf: The leaf.
    ///   - workspace: Scratch memory.
    private func testPosition(
        of volume: inout MovingVolume, in leaf: CollisionLeaf, using workspace: inout TraceWorkspace
    ) {
        for entry in leaf.brushes {
            let index = leafBrushes[entry]
            guard workspace.visitBrush(index), !brushes[index].contents.isDisjoint(with: volume.mask) else { continue }
            testPosition(of: &volume, in: brushes[index])
            if volume.result.isAllSolid { return }
        }
        guard volume.curves.contains(.solid) else { return }
        for entry in leaf.patches {
            let index = leafPatches[entry]
            guard workspace.visitPatch(index), !patches[index].contents.isDisjoint(with: volume.mask) else { continue }
            if patches[index].collider.contains(volume) { return volume.result.block(by: patches[index].contents) }
        }
    }

    /// Moves a volume through what is in a leaf (`CM_TraceThroughLeaf`, `cm_trace.c`).
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - leaf: The leaf.
    ///   - workspace: Scratch memory.
    private func trace(
        _ volume: inout MovingVolume, through leaf: CollisionLeaf, using workspace: inout TraceWorkspace
    ) {
        for entry in leaf.brushes {
            let index = leafBrushes[entry]
            guard workspace.visitBrush(index), !brushes[index].contents.isDisjoint(with: volume.mask) else { continue }
            trace(&volume, through: brushes[index])
            if volume.result.fraction == 0 { return }
        }
        guard volume.curves.contains(.solid) else { return }
        for entry in leaf.patches {
            let index = leafPatches[entry]
            guard workspace.visitPatch(index), !patches[index].contents.isDisjoint(with: volume.mask) else { continue }
            let fraction = volume.result.fraction
            patches[index].collider.trace(&volume, using: &workspace)
            if volume.result.fraction < fraction {
                volume.result.surfaceFlags = patches[index].surfaceFlags
                volume.result.contents = patches[index].contents
            }
            if volume.result.fraction == 0 { return }
        }
    }

    /// How far a box is taken to reach at a slanted plane of the tree, in world units (`CM_TraceThroughTree`,
    /// `cm_trace.c`).
    ///
    /// An axial solid behind such a plane can stick out of it, so id looks far on both sides. "This is silly" is its
    /// own remark.
    private static let slantedReach: Float = 2048

    /// Moves a volume through the tree, the nearer side of each plane first (`CM_TraceThroughTree`, `cm_trace.c`).
    ///
    /// id does it by recursion. A map from a server can be deep enough to use up a task's stack that way, so here the
    /// parts still to come wait in the workspace.
    ///
    /// - Parameters:
    ///   - volume: The volume.
    ///   - whole: The whole way, at the tree's root.
    ///   - workspace: Scratch memory.
    private func traceTree(_ volume: inout MovingVolume, along whole: TreeWay, using workspace: inout TraceWorkspace) {
        workspace.waiting.append(whole)
        while let way = workspace.waiting.popLast() {
            // Something nearer has been hit already.
            if volume.result.fraction <= way.from { continue }
            switch way.child {
            case .leaf(let index): trace(&volume, through: leafs[index], using: &workspace)
            case .node(let index): split(way, at: nodes[index], for: volume, into: &workspace.waiting)
            }
        }
    }

    /// Divides a way between the two sides of a node's plane.
    ///
    /// - Parameters:
    ///   - way: The way.
    ///   - node: The node.
    ///   - volume: The volume that moves.
    ///   - waiting: The list that gets the parts, the nearer one last.
    private func split(_ way: TreeWay, at node: MapNode, for volume: MovingVolume, into waiting: inout [TreeWay]) {
        let plane = planes[node.planeIndex]
        let (start, end) = (plane.height(of: way.start), plane.height(of: way.end))
        let reach =
            plane.kind != .nonAxial
            ? volume.extent(along: Int(plane.kind.rawValue)) : volume.isPoint ? 0 : Self.slantedReach
        if start >= reach + 1, end >= reach + 1 { return waiting.append(way.entering(node.front)) }
        if start < -reach - 1, end < -reach - 1 { return waiting.append(way.entering(node.back)) }
        let (near, far) = start < end ? (node.back, node.front) : (node.front, node.back)
        let overlap = Self.overlap(from: start, to: end, reach: reach)
        let (leaving, entering) = (way.point(at: overlap.leaving), way.point(at: overlap.entering))
        waiting.append(
            TreeWay(child: far, start: entering.position, end: way.end, from: entering.fraction, to: way.to))
        waiting.append(
            TreeWay(child: near, start: way.start, end: leaving.position, from: way.from, to: leaving.fraction))
    }

    /// Returns where a way leaves the near side of a plane and where it enters the far side.
    ///
    /// The two parts overlap by the volume's size and a little more, so that nothing at the plane is missed.
    ///
    /// - Parameters:
    ///   - start: How far the way's start is in front of the plane, in world units.
    ///   - end: How far its end is in front of the plane.
    ///   - reach: How far the volume reaches from its middle.
    /// - Returns: Two fractions of the way, from 0 to 1.
    private static func overlap(from start: Float, to end: Float, reach: Float) -> (leaving: Float, entering: Float) {
        guard start != end else { return (1, 0) }
        let epsilon = CollisionEpsilon.surfaceClip
        let inverse = Double(1 / (start - end))
        let leaving = start < end ? start - reach : start + reach
        let entering = start < end ? Double(start + reach) + epsilon : Double(start - reach) - epsilon
        return (Float((Double(leaving) + epsilon) * inverse).clamped, Float(entering * inverse).clamped)
    }
}

extension MovingVolume {
    /// Returns how far the box reaches from its middle (`extents`, `cm_local.h`).
    ///
    /// - Parameter axis: The axis, from 0 for x.
    /// - Returns: The distance in world units.
    fileprivate func extent(along axis: Int) -> Float { isPoint ? 0 : box.maximum[axis] }
}

extension Float {
    /// The number, or the nearer of 0 and 1 when it isn't between them.
    fileprivate var clamped: Float { self < 0 ? 0 : self > 1 ? 1 : self }
}
