// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

extension ViewFrontEnd {
    /// The nodes each task of the leaf marking tests.
    static let nodesPerTask = 2_048

    /// Adds the world's visible surfaces (`R_AddWorldSurfaces`, `tr_world.c`).
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - materials: The registry.
    ///   - areaChanged: Whether the view's area mask differs from the last one.
    mutating func addWorld(_ world: RenderWorld, materials: MaterialRegistry, areaChanged: Bool) {
        currentEntity = SortKey.worldEntity
        markLeaves(world, areaChanged: areaChanged)
        parameters.visibleBounds = .empty
        // `1 << 32` is 1 on id's machines, so 32 lights give no bits at all.
        let lightBits = lights.count >= 32 ? 0 : (1 << lights.count) - 1
        addNode(0, planeBits: 15, lightBits: lightBits, world: world, materials: materials)
        flushCandidates(world: world, materials: materials)
    }

    /// Marks the leaves, and the nodes above them, that the view's cluster can see through open areas
    /// (`R_MarkLeaves`).
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - areaChanged: Whether the view's area mask changed, which forces a new marking.
    private mutating func markLeaves(_ world: RenderWorld, areaChanged: Bool) {
        if settings.locksVisibility { return }
        let cluster = world.nodes[world.leaf(containing: parameters.visibilityOrigin)].cluster
        if markedCluster == cluster && !areaChanged && !mustMark { return }
        mustMark = false
        markCount += 1
        markedCluster = cluster
        if settings.ignoresVisibility || cluster == -1 {
            // Leaves have no contents in the renderer's tree, so none counts as solid.
            for index in nodeMarks.indices { nodeMarks[index] = markCount }
            return
        }
        let row = world.visibleClusters(from: cluster)
        let areaMask = areaMask
        // Which leaves are seen is split by ranges of nodes; their parents are then marked in node order.
        let seen = ParallelStage.mapNow(
            ParallelStage.ranges(count: world.nodes.count, size: Self.nodesPerTask), isParallel: settings.isParallel
        ) { range in
            range.filter { index in
                let node = world.nodes[index]
                guard (0..<world.clusterCount).contains(node.cluster) else { return false }
                if let row, row[row.startIndex + node.cluster >> 3] & UInt8(1 << (node.cluster & 7)) == 0 {
                    return false
                }
                // id reads `areamask[-1]` for a leaf in area -1 (two in q3tourney4): the top byte of
                // `rdflags`, whose bit 7 is never set, so such a leaf is always open.
                guard areaMask.indices.contains(node.area >> 3) else { return true }
                return areaMask[node.area >> 3] & UInt8(1 << (node.area & 7)) == 0
            }
        }
        for index in seen.joined() {
            var parent: Int? = index
            while let marked = parent, nodeMarks[marked] != markCount {
                nodeMarks[marked] = markCount
                parent = world.nodes[marked].parent
            }
        }
    }

    /// Walks a node of the tree, front side first, and adds the surfaces of the visible leaves inside the
    /// frustum (`R_RecursiveWorldNode`).
    ///
    /// - Parameters:
    ///   - start: The node.
    ///   - planeBits: The frustum planes still to test, a bit each; a node wholly in front of one clears it.
    ///   - lightBits: The lights that may reach the node, a bit each.
    ///   - world: The world.
    ///   - materials: The registry.
    private mutating func addNode(
        _ start: Int, planeBits: Int, lightBits: Int, world: RenderWorld, materials: MaterialRegistry
    ) {
        var index = start
        var planeBits = planeBits
        var lightBits = lightBits
        while true {
            if nodeMarks[index] != markCount { return }
            let node = world.nodes[index]
            if !settings.ignoresCulling {
                for plane in 0..<4 where planeBits & 1 << plane != 0 {
                    let sides = parameters.frustum[plane].sides(of: node.bounds)
                    if sides == .back { return }
                    if sides == .front { planeBits &= ~(1 << plane) }
                }
            }
            guard let planeIndex = node.planeIndex else { break }
            var childLights = SIMD2<Int>(0, 0)
            if lightBits != 0 {
                let plane = world.planes[planeIndex]
                for (light, dynamic) in lights.enumerated() where lightBits & 1 << light != 0 {
                    let distance = dynamic.origin.dot(plane.normal) - plane.distance
                    if distance > -dynamic.radius { childLights.x |= 1 << light }
                    if distance < dynamic.radius { childLights.y |= 1 << light }
                }
            }
            addNode(node.children.x, planeBits: planeBits, lightBits: childLights.x, world: world, materials: materials)
            index = node.children.y
            lightBits = childLights.y
        }
        let leaf = world.nodes[index]
        speeds.leaves += 1
        parameters.visibleBounds.minimum = pointwiseMin(parameters.visibleBounds.minimum, leaf.bounds.minimum)
        parameters.visibleBounds.maximum = pointwiseMax(parameters.visibleBounds.maximum, leaf.bounds.maximum)
        for mark in leaf.markSurfaces {
            addSurface(world.markSurfaces[mark], lightBits: lightBits)
        }
    }

    /// Queues one surface for culling unless this view already has it (`R_AddWorldSurface`).
    ///
    /// The surface is culled, and added if it stays, at the next ``flushCandidates(world:materials:)``, which
    /// the world and each brush model call when their walk ends.
    ///
    /// - Parameters:
    ///   - surfaceIndex: The surface's index in the world.
    ///   - lightBits: The lights that may reach it, a bit each.
    mutating func addSurface(_ surfaceIndex: Int, lightBits: Int) {
        if surfaceViews[surfaceIndex] == viewCount { return }
        surfaceViews[surfaceIndex] = viewCount
        candidates.append(SurfaceCandidate(surface: surfaceIndex, lightBits: lightBits))
    }
}
