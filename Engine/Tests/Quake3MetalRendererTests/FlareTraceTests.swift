// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// 11.6's flares against id's `tr_flares.c`: where each flare lands, how it fades frame by frame, which are dropped,
/// and the squares drawn, bit for bit.
///
/// id read the depth buffer as it drew; the port asks the GPU and uses the answer a frame later (doc D-17), which
/// ``FlareTests`` checks. Here the depth buffer is the trace's table, and its answers reach ``FlareTracker`` in the
/// same frame, as they reached id's code.
@Suite("Flare trace", .tags(.parity))
struct FlareTraceTests {
    @Test("Flares are placed, faded, dropped and drawn as id's, bit for bit")
    func matchesReference() throws {
        let trace = try ReferenceTrace(named: "assets-flares.txt")
        var replay = FlareReplay()
        var counts = (tests: 0, quads: 0, full: 0)
        for step in trace.steps {
            let rows = replay.run(step)
            #expect(rows == MaterialReplay.comparable(step), "\(step)")
            counts.tests += rows.count { $0.first == "flaretest" }
            counts.quads += rows.count { $0.first == "flarequad" }
            counts.full += rows.count { $0.first == "flare" && $0[1].split(separator: " ")[6] == "3f800000" }
        }
        #expect(counts.tests == 670)
        #expect(counts.quads == 2_508)
        #expect(counts.full > 100, "flares at full brightness: \(counts.full)")
    }
}

/// The port's side of `assets-flares.txt`: ``FlareProjection``, ``FlareTracker`` and
/// ``FramePlanner/flareQuad(_:viewportWidth:flareSize:identityLight:)`` run on each step.
///
/// ```swift
/// var replay = FlareReplay()
/// for step in trace.steps { #expect(replay.run(step) == MaterialReplay.comparable(step)) }
/// ```
struct FlareReplay {
    /// The flares, from frame to frame.
    private var tracker = FlareTracker()

    /// The current view.
    private var view = ViewParameters(
        origin: .zero, axis: .identity, fieldOfView: SIMD2(90, 90), viewport: SIMD4(0, 0, 640, 480))

    /// The current view's matrices as id's.
    private var projection: FlareProjection?

    /// The light that leaves a texture as it is (`tr.identityLight`), from the last `stagelight`.
    private var identityLight: Float = 1

    /// The depth buffer's values the script set, by pixel; every other pixel holds 1.
    private var depths: [SIMD2<Int32>: Float] = [:]

    /// Runs one step and returns the rows id's code wrote for it.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows, each a label and its values.
    mutating func run(_ step: ReferenceTrace.Step) -> [[String]] {
        switch step.verb {
        case "flareframe":
            tracker.beginFrame(results: [])
        case "stagelight":
            identityLight = 1 / Float(1 << step.number(0))
        case "flareview":
            view = ViewParameters(
                origin: Self.vector(step, 0),
                axis: Axis(forward: Self.vector(step, 3), left: Self.vector(step, 6), up: Self.vector(step, 9)),
                fieldOfView: SIMD2(Self.float(step, 12), Self.float(step, 13)),
                viewport: SIMD4((14..<18).map { Int32(step.number($0)) }))
            view.isPortal = step.number(18) != 0
            view.farDistance = 2048
            tracker.sceneNumber = step.number(19)
            projection = FlareProjection(view, zNear: 4)
            return [["flareviewed", SkyReplay.bits(identityLight)]]
        case "flareadd":
            return [add(step)]
        case "flaredepth":
            depths[SIMD2(Int32(step.number(0)), Int32(step.number(1)))] = Self.float(step, 2)
        case "flaredepthclear":
            depths.removeAll()
        case "flarerender":
            return render(time: Int32(step.number(0)))
        default:
            break
        }
        return []
    }

    /// Adds a flare as `RB_AddFlare`, and returns its `flareadded` row.
    ///
    /// - Parameter step: The step: the surface, the fog, the point, the colour, the normal or `-`, and the time.
    /// - Returns: The flare's state, or `none` when it was left out.
    private mutating func add(_ step: ReferenceTrace.Step) -> [String] {
        let hasNormal = step.fields.count == 12
        let key = FlareKey(surface: step.number(0), scene: tracker.sceneNumber, isPortal: view.isPortal)
        let point = Self.vector(step, 2)
        guard let projection, let (window, eyeZ) = projection.place(point),
            tracker.add(
                key, fog: step.number(1), colour: Self.vector(step, 5), point: point,
                normal: hasNormal ? Self.vector(step, 8) : nil, viewOrigin: view.origin, window: window, eyeZ: eyeZ,
                time: Int32(step.number(hasNormal ? 11 : 9))),
            let flare = tracker.flares.first(where: { $0.key == key })
        else { return ["flareadded", "none"] }
        return Self.row("flareadded", flare)
    }

    /// Tests and draws the view's flares as `RB_RenderFlares`, and returns the rows of the tests, the squares and
    /// the flares kept.
    ///
    /// - Parameter time: The view's time in milliseconds.
    /// - Returns: The rows.
    private mutating func render(time: Int32) -> [[String]] {
        guard let projection else { return [] }
        // RB_TestFlare's comparison, on the trace's depth table.
        let matrix = projection.projectionMatrix
        var results: [FlareKey: Bool] = [:]
        for flare in tracker.flares {
            let depth = depths[SIMD2(Int32(flare.window.x), Int32(flare.window.y))] ?? 1
            let screenZ = matrix[14] / ((2 * depth - 1) * matrix[11] - matrix[10])
            results[flare.key] = (-flare.eyeZ - -screenZ) < 24
        }
        let (tested, drawn) = tracker.test(
            scene: tracker.sceneNumber, isPortal: view.isPortal, time: time, fade: 7, results: results)
        var rows = tested.map { ["flaretest", "\(Int32($0.window.x)) \(Int32($0.window.y))"] }
        for flare in drawn {
            let corners = FramePlanner.flareQuad(
                flare, viewportWidth: Float(view.viewport.z), flareSize: 40, identityLight: identityLight)
            for (index, corner) in corners.enumerated() {
                let floats = [
                    corner.position.x, corner.position.y, corner.position.z, corner.texture.x, corner.texture.y,
                ]
                let colour = [corner.colour.x, corner.colour.y, corner.colour.z, corner.colour.w]
                let values = floats.map(SkyReplay.bits) + colour.map { String($0) }
                rows.append(["flarequad", "\(flare.fog) \(index) " + values.joined(separator: " ")])
            }
        }
        return rows + tracker.flares.map { Self.row("flare", $0) }
    }

    /// Returns a flare's row as `assets_flares.c` writes it.
    ///
    /// - Parameters:
    ///   - label: The row's label.
    ///   - flare: The flare.
    /// - Returns: The label, then the surface, scene, portal flag, frame added, visibility, fade time, intensity
    ///   (`-` for `flareadded`, whose intensity id leaves stale), pixel, depth, colour and fog.
    private static func row(_ label: String, _ flare: Flare) -> [String] {
        let values: [String] =
            [
                "\(flare.key.surface)", "\(flare.key.scene)", flare.key.isPortal ? "1" : "0", "\(flare.addedFrame)",
                flare.isVisible ? "1" : "0", "\(flare.fadeTime)",
                label == "flareadded" ? "-" : SkyReplay.bits(flare.drawIntensity),
                "\(Int32(flare.window.x))", "\(Int32(flare.window.y))", SkyReplay.bits(flare.eyeZ),
            ] + [flare.colour.x, flare.colour.y, flare.colour.z].map(SkyReplay.bits) + ["\(flare.fog)"]
        return [label, values.joined(separator: " ")]
    }

    /// Returns a step's field read as id's `strtof` reads it.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - index: The field's position.
    /// - Returns: The number, or 0 when the field isn't one.
    private static func float(_ step: ReferenceTrace.Step, _ index: Int) -> Float {
        Float(step.field(index)) ?? 0
    }

    /// Returns three of a step's fields as a vector.
    ///
    /// - Parameters:
    ///   - step: The step.
    ///   - first: The position of the first component.
    /// - Returns: The vector.
    private static func vector(_ step: ReferenceTrace.Step, _ first: Int) -> Vector3 {
        Vector3(float(step, first), float(step, first + 1), float(step, first + 2))
    }
}
