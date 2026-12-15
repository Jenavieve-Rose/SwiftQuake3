// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation

/// A world surface the walk reached, waiting to be culled (chunk 10.8).
///
/// ``ViewFrontEnd`` collects these in the order id's walk adds surfaces, then culls them in ranges that may run
/// at once, and adds the survivors in the same order, so the draw list never depends on which range finished
/// first.
///
/// ```swift
/// frontEnd.candidates.append(SurfaceCandidate(surface: 12, lightBits: 0b11))
/// ```
struct SurfaceCandidate: Equatable, Sendable {
    /// The surface's index in ``RenderWorld/surfaces``.
    let surface: Int

    /// The lights that may reach it, a bit each.
    let lightBits: Int
}

/// What culling one range of candidates kept, and what it counted.
///
/// Made by ``ViewFrontEnd/cull(_:world:materials:)`` from a frozen copy of the front end; the merge adds
/// ``kept`` in order and joins ``speeds`` to the view's counters.
struct CulledRange: Sendable {
    /// The surfaces that stayed, in the range's order, each with the lights that reach it.
    var kept: [(surface: Int, lights: Int)] = []

    /// The patch culls and light tests the range made.
    var speeds = FrontEndSpeeds()
}

extension ViewFrontEnd {
    /// The candidates each culling task judges.
    static let candidatesPerTask = 256

    /// Culls the queued candidates and adds the ones that stay, in the order they were queued.
    ///
    /// The ranges run at once when ``WorldSettings/isParallel`` is set (``culledRanges(world:materials:)``); the
    /// survivors are then added here, range by range.
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - materials: The registry.
    mutating func flushCandidates(world: RenderWorld, materials: MaterialRegistry) {
        defer { candidates.removeAll(keepingCapacity: true) }
        guard !candidates.isEmpty else { return }
        let results = culledRanges(world: world, materials: materials.materials)
        for result in results {
            speeds.add(result.speeds)
            for (index, touched) in result.kept {
                let surface = world.surfaces[index]
                addDraw(
                    .world(index), material: materials[surface.material], fog: surface.fogIndex,
                    dynamicLight: touched != 0 ? 1 : 0, lightBits: UInt32(truncatingIfNeeded: touched))
            }
        }
    }

    /// Culls the queued candidates in ranges, at once when ``WorldSettings/isParallel`` is set.
    ///
    /// Each range reads the front end, unchanged while they run, and writes only its own result. The method doesn't
    /// mutate, so the tasks borrow the front end: a copy held while the survivors are added would make the
    /// first new draw surface copy the whole ring (A10.1).
    ///
    /// - Parameters:
    ///   - world: The world.
    ///   - materials: The registry's materials, by handle.
    /// - Returns: Each range's survivors and counters, in order.
    private func culledRanges(world: RenderWorld, materials: [Material]) -> [CulledRange] {
        let ranges = ParallelStage.ranges(count: candidates.count, size: Self.candidatesPerTask)
        return ParallelStage.mapNow(ranges, isParallel: settings.isParallel) { range in
            cull(candidates[range], world: world, materials: materials)
        }
    }

    /// Returns the candidates of a range that culling keeps, and the lights that reach each.
    ///
    /// - Parameters:
    ///   - range: The candidates.
    ///   - world: The world.
    ///   - materials: The registry's materials, by handle.
    /// - Returns: The survivors in order, and the range's counters.
    func cull(_ range: ArraySlice<SurfaceCandidate>, world: RenderWorld, materials: [Material]) -> CulledRange {
        var result = CulledRange()
        for candidate in range {
            let surface = world.surfaces[candidate.surface]
            if isCulled(surface.shape, material: materials[surface.material.rawValue], speeds: &result.speeds) {
                continue
            }
            let touched =
                candidate.lightBits != 0
                ? lightsTouching(surface.shape, lightBits: candidate.lightBits, speeds: &result.speeds) : 0
            result.kept.append((candidate.surface, touched))
        }
        return result
    }

    /// Returns `true` if a surface is wholly out of view or faces away; otherwise, `false` (`R_CullSurface`).
    ///
    /// - Parameters:
    ///   - shape: The surface's geometry.
    ///   - material: Its material, whose culling decides which side of a face is drawn.
    ///   - speeds: The counters a patch's culls are added to.
    /// - Returns: Whether to leave the surface out.
    private func isCulled(_ shape: WorldSurfaceShape, material: Material, speeds: inout FrontEndSpeeds) -> Bool {
        if settings.ignoresCulling { return false }
        switch shape {
        case .grid(let grid):
            return isCulled(grid, speeds: &speeds)
        case .triangles(let triangles):
            return cull(localBox: triangles.bounds) == .outside
        case .face(let face):
            guard material.culling != .none, settings.cullsFacePlanes else { return false }
            let distance = orientation.viewOrigin.dot(face.plane.normal)
            if material.culling == .back { return distance < face.plane.distance - 8 }
            return distance > face.plane.distance + 8
        case .flare, .skipped:
            return false
        }
    }

    /// Returns `true` if a patch is wholly out of view; otherwise, `false` (`R_CullGrid`).
    ///
    /// - Parameters:
    ///   - grid: The patch.
    ///   - speeds: The counters its sphere and box tests are added to.
    /// - Returns: Whether to leave it out: always when `r_nocurves` is on.
    private func isCulled(_ grid: PatchGrid, speeds: inout FrontEndSpeeds) -> Bool {
        if settings.omitsCurves { return true }
        let centre = currentEntity == SortKey.worldEntity ? grid.localOrigin : orientation.worldPoint(grid.localOrigin)
        switch cull(point: centre, radius: grid.meshRadius) {
        case .outside:
            speeds.patchSphereCulls.z += 1
            return true
        case .clipped:
            speeds.patchSphereCulls.y += 1
            let box = cull(localBox: grid.bounds)
            switch box {
            case .inside: speeds.patchBoxCulls.x += 1
            case .clipped: speeds.patchBoxCulls.y += 1
            case .outside: speeds.patchBoxCulls.z += 1
            }
            return box == .outside
        case .inside:
            speeds.patchSphereCulls.x += 1
            return false
        }
    }

    /// Returns the lights among `lightBits` that reach a surface (`R_DlightSurface`).
    ///
    /// - Parameters:
    ///   - shape: The surface's geometry.
    ///   - lightBits: The lights to test, a bit each.
    ///   - speeds: The counters the surface is added to as lit or as culled.
    /// - Returns: The lights that reach it, a bit each; triangle soups keep every one, and other kinds none.
    private func lightsTouching(_ shape: WorldSurfaceShape, lightBits: Int, speeds: inout FrontEndSpeeds) -> Int {
        var bits = lightBits
        switch shape {
        case .face(let face):
            for (index, light) in lights.enumerated() where bits & 1 << index != 0 {
                let distance = light.origin.dot(face.plane.normal) - face.plane.distance
                if distance < -light.radius || distance > light.radius { bits &= ~(1 << index) }
            }
            if bits == 0 { speeds.dynamicLightSurfacesCulled += 1 }
        case .grid(let grid):
            for (index, light) in lights.enumerated() where bits & 1 << index != 0 {
                let low = light.origin - light.radius
                let high = light.origin + light.radius
                if any(low .> grid.bounds.maximum) || any(high .< grid.bounds.minimum) { bits &= ~(1 << index) }
            }
            if bits == 0 { speeds.dynamicLightSurfacesCulled += 1 }
        case .triangles:
            break
        case .flare, .skipped:
            bits = 0
        }
        if bits != 0 { speeds.dynamicLightSurfaces += 1 }
        return bits
    }
}
