// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

/// Runs the trace of id's `tr_bsp.c`, `tr_curve.c`, `tr_world.c`, `tr_main.c`, `tr_scene.c`, `tr_light.c`,
/// `tr_model.c`, `tr_mesh.c` and `RB_SurfaceMesh` on a synthetic map through the port's world loader, model loader
/// and front end (T10.1, T10.3, T10.4, T11.1).
///
/// The map, made by `Reference/render.py`, has faces of every culling, patches that share edges, a nodraw patch,
/// a triangle soup, a flare, a fog, a door and a light grid with holes. Its trace loads it twice (lightmapped,
/// then vertex lit with coarser curves), tessellates patches from near and far, draws 60 seeded views with
/// entities, sprites, lights, polygons and area masks, one view past the light and entity limits, and samples the
/// grid at 200 points. Then it registers models of three levels, broken and missing ones and skins, interpolates
/// tags, and draws 40 views of models near and far with blended, wrapped and invalid frames, skins, custom
/// materials, shadows and every model flag, checking the level each picks and the points each blends. It runs with `com_parallel` 0 and 1, which must both give id's rows (T10.7).
@Suite("World trace", .tags(.parity))
struct WorldTraceTests {
    @Test("Worlds, patch tessellations, sorted views and light samples are id's", arguments: [false, true])
    func matchesReference(isParallel: Bool) throws {
        let trace = try ReferenceTrace(named: "assets-world.txt")
        var replay = try WorldReplay(trace, isParallel: isParallel)
        for step in trace.steps { #expect(try replay.run(step) == WorldReplay.comparable(step), "\(step)") }
    }
}
