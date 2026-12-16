// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

extension MetalSceneRenderer {
    /// Returns the `r_speeds` report of a frame and zeroes the front end's counters (`R_PerformanceCounters`,
    /// `tr_cmds.c`); `nil` when `r_speeds` is 0 or its mode prints nothing.
    ///
    /// As in id, the front end's counters are this frame's and the back end's the last frame's, because the
    /// report comes before the back end draws. Overdraw (`dc`) is 0: `r_measureOverdraw` has no stencil count
    /// here.
    ///
    /// ```swift
    /// if let report = speedsReport(imageBytes: lastImageBytes) { notices.append(report) }
    /// ```
    ///
    /// - Parameter imageBytes: The texels of every texture the last frame bound (`R_SumOfUsedImages`).
    /// - Returns: The lines to print.
    func speedsReport(imageBytes: Int) -> ConsoleNotice? {
        let front = frontEnd.takeSpeeds()
        let back = planner?.speeds ?? BackEndSpeeds()
        switch worldSettings.speeds {
        case 1:
            let megatexels = Self.fixed(Double(Float(imageBytes) / 1_000_000), digits: 2)
            return ConsoleNotice(
                "\(back.batches)/\(back.surfaces) shaders/surfs \(front.leaves) leafs \(back.vertices) verts "
                    + "\(back.indexes / 3)/\(back.totalIndexes / 3) tris \(megatexels) mtex 0.00 dc\n")
        case 2:
            let (sphere, box) = (front.patchSphereCulls, front.patchBoxCulls)
            let (models, boxes) = (front.modelSphereCulls, front.modelBoxCulls)
            return ConsoleNotice(
                "(patch) \(sphere.x) sin \(sphere.y) sclip  \(sphere.z) sout \(box.x) bin \(box.y) bclip \(box.z) bout\n"
                    + "(md3) \(models.x) sin \(models.y) sclip  \(models.z) sout \(boxes.x) bin \(boxes.y) bclip "
                    + "\(boxes.z) bout\n")
        case 3:
            return ConsoleNotice("viewcluster: \(front.viewCluster)\n")
        case 4:
            guard back.lightVertices != 0 else { return nil }
            return ConsoleNotice(
                "dlight srf:\(front.dynamicLightSurfaces)  culled:\(front.dynamicLightSurfacesCulled)  "
                    + "verts:\(back.lightVertices)  tris:\(back.lightIndexes / 3)\n")
        case 5:
            return ConsoleNotice("zFar: \(Self.fixed(Double(front.farDistance), digits: 0))\n")
        case 6:
            return ConsoleNotice(
                "flare adds:\(back.flareAdds) tests:\(back.flareTests) renders:\(back.flareRenders)\n")
        default:
            return nil
        }
    }

    /// Returns a number with a fixed count of decimals, as `%.Nf` in `printf` writes a non-negative one.
    ///
    /// ```swift
    /// MetalSceneRenderer.fixed(1.005, digits: 2)  // "1.00", as the double nearest 1.005 is just below it
    /// ```
    ///
    /// - Parameters:
    ///   - value: The number, 0 or more.
    ///   - digits: The decimals, 0 to 6.
    /// - Returns: The text.
    static func fixed(_ value: Double, digits: Int) -> String {
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        let units = Int((value * scale).rounded(.toNearestOrEven))
        guard digits > 0 else { return "\(units)" }
        let whole = units / Int(scale)
        let fraction = String(units % Int(scale))
        return "\(whole)." + String(repeating: "0", count: digits - fraction.count) + fraction
    }

    /// Returns the texels of every distinct texture a plan's passes bind (`R_SumOfUsedImages`, `tr_image.c`).
    ///
    /// - Parameters:
    ///   - plan: The plan.
    ///   - registry: The textures' entries.
    /// - Returns: The sum of each texture's uploaded width times height.
    static func imageBytes(of plan: FramePlan, registry: TextureRegistry) -> Int {
        var seen = Set<Int>()
        var total = 0
        for draw in plan.draws {
            for handle in [draw.texture0, draw.texture1].compactMap(\.self)
            where registry.entries.indices.contains(handle.rawValue) && seen.insert(handle.rawValue).inserted {
                total += registry[handle].uploadWidth * registry[handle].uploadHeight
            }
        }
        return total
    }
}
