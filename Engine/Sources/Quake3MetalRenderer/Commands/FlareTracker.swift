// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_flares.c`.

import Quake3Foundation

/// What tells one flare from another: its surface, the scene of the frame and whether a portal shows it.
///
/// A surface seen in two scenes of one frame, or both directly and through a portal, has a flare for each.
struct FlareKey: Hashable, Sendable {
    /// The world surface's index in ``RenderWorld/surfaces``.
    var surface: Int

    /// The scene's number in its frame, from 0 (`frameSceneNum`).
    var scene: Int

    /// A Boolean value that indicates whether the flare was seen through a portal or in a mirror (`inPortal`).
    var isPortal: Bool
}

/// A flare the back end keeps from frame to frame, to fade it in and out (`flare_t`).
struct Flare: Equatable, Sendable {
    /// Which flare it is.
    var key: FlareKey

    /// The frame that last added it (`addedFrame`), or -1 before any has.
    var addedFrame = -1

    /// A Boolean value that indicates whether the last test found it in view.
    var isVisible = false

    /// The time, in milliseconds, its fade began (`fadeTime`).
    var fadeTime: Int32 = 0

    /// How bright it is drawn, 0 to 1 (`drawIntensity`).
    var drawIntensity: Float = 0

    /// The fog it is in, 0 for none.
    var fog = 0

    /// Its red, green and blue, each 0 to 1, dimmed as its surface turns away from the viewer.
    var colour = Vector3.zero

    /// Its pixel, in the frame's window coordinates: from the bottom-left corner, the viewport's offset included.
    var window = SIMD2<Float>.zero

    /// How far in front of the viewer it is, negative (`eyeZ`, OpenGL's eye space).
    var eyeZ: Float = 0
}

/// The flares of the last frames, with their fading, and the depth tests the GPU made for them.
///
/// It holds what `tr_flares.c` kept in `r_activeFlares`. id read the depth buffer under each flare with `glReadPixels` as it drew; the port asks the GPU instead, and
/// uses the answer a frame later (doc D-17). The planner calls ``beginFrame(results:)`` with the last frame's
/// answers, ``add(_:fog:colour:point:normal:viewOrigin:window:eyeZ:time:)`` for each flare a view sees, and
/// ``test(scene:isPortal:time:fade:results:)`` at the end of each view, then makes a depth test for each tested flare and
/// records it with ``tests``.
///
/// ```swift
/// var tracker = FlareTracker()
/// tracker.beginFrame(results: [])
/// _ = tracker.add(
///     key, fog: 0, colour: colour, point: centre, normal: nil, viewOrigin: eye, window: pixel, eyeZ: -300, time: 0)
/// let (tested, drawn) = tracker.test(scene: 0, isPortal: false, time: 0, fade: 7, results: tracker.lastResults)
/// ```
struct FlareTracker: Sendable {
    /// The most flares kept at once (`MAX_FLARES`).
    static let capacity = 128

    /// The flares, the newest first, as id's list.
    private(set) var flares: [Flare] = []

    /// The frame's number, counted from 1 (`tr.frameCount`).
    private(set) var frameCount = 0

    /// The number of the scene being drawn in the frame (`tr.frameSceneNum`).
    var sceneNumber = 0

    /// The flares the GPU tested this frame, in the order of their tests.
    var tests: [FlareKey] = []

    /// What the last frame's tests found: `true` where the flare was in view.
    private(set) var lastResults: [FlareKey: Bool] = [:]

    /// Starts a frame with the last frame's test results, counting it as `RE_BeginFrame` counts `tr.frameCount`.
    ///
    /// - Parameter results: One value for each of the last frame's ``tests``, in order; fewer when the GPU's
    ///   answers weren't read, and the flares without one count as hidden.
    mutating func beginFrame(results: [Bool]) {
        lastResults = [:]
        for (key, result) in zip(tests, results) { lastResults[key] = result }
        tests = []
        frameCount += 1
        sceneNumber = 0
    }

    /// Adds a flare a view sees, or refreshes the one it already has (`RB_AddFlare`, after its checks that the
    /// point is in view).
    ///
    /// A flare the last frame didn't add starts hidden, faded out two seconds ago.
    ///
    /// - Parameters:
    ///   - key: Which flare.
    ///   - fog: The fog it is in, 0 for none.
    ///   - colour: Its colour, each 0 to 1.
    ///   - point: Its centre in the world.
    ///   - normal: The direction its surface faces, which dims it as it turns away; `nil` for none.
    ///   - viewOrigin: The viewer's position in the world.
    ///   - window: Its pixel in the frame's window coordinates.
    ///   - eyeZ: Its depth in OpenGL's eye space, negative in front of the viewer.
    ///   - time: The view's time in milliseconds.
    /// - Returns: `true` if it was added or refreshed; `false` when ``capacity`` flares are already kept.
    mutating func add(
        _ key: FlareKey, fog: Int, colour: Vector3, point: Vector3, normal: Vector3?, viewOrigin: Vector3,
        window: SIMD2<Float>, eyeZ: Float, time: Int32
    ) -> Bool {
        let index: Int
        if let found = flares.firstIndex(where: { $0.key == key }) {
            index = found
        } else {
            guard flares.count < Self.capacity else { return false }
            flares.insert(Flare(key: key), at: 0)
            index = 0
        }
        if flares[index].addedFrame != frameCount - 1 {
            flares[index].isVisible = false
            flares[index].fadeTime = time &- 2000
        }
        flares[index].addedFrame = frameCount
        flares[index].fog = fog
        flares[index].colour = colour
        if let normal {
            // VectorNormalizeFast, then the light dims as the surface turns away.
            flares[index].colour = colour * (viewOrigin - point).approximatelyNormalized.dot(normal)
        }
        flares[index].window = window
        flares[index].eyeZ = eyeZ
        return true
    }

    /// Fades the flares of one view, drops the stale and the faded-out, and returns which to test and draw.
    ///
    /// This is `RB_RenderFlares`' first loop with `RB_TestFlare`. A flare the last frame didn't add is dropped. One of this view that the last tests found in view brightens
    /// at `fade` per second from when it was first found, one out of view dims as fast; a flare without a test
    /// counts as out of view. One that ends dark is dropped, though still tested, so that it comes back once in
    /// view.
    ///
    /// - Parameters:
    ///   - scene: The view's scene number.
    ///   - isPortal: A Boolean value that indicates whether the view is through a portal or a mirror.
    ///   - time: The view's time in milliseconds.
    ///   - fade: Its fade rate, in its whole range per second (`r_flareFade`).
    ///   - results: What the depth tests found: `true` for each flare found in view; the planner passes
    ///     ``lastResults``, the last frame's.
    /// - Returns: The view's flares to test, and those of them to draw with their ``Flare/drawIntensity``.
    mutating func test(
        scene: Int, isPortal: Bool, time: Int32, fade: Float, results: [FlareKey: Bool]
    ) -> (tested: [Flare], drawn: [Flare]) {
        var kept: [Flare] = []
        var tested: [Flare] = []
        var drawn: [Flare] = []
        for var flare in flares {
            // Throw out any flares that weren't added last frame.
            if flare.addedFrame < frameCount - 1 { continue }
            flare.drawIntensity = 0
            if flare.key.scene == scene && flare.key.isPortal == isPortal {
                tested.append(flare)
                let isVisible = results[flare.key] ?? false
                if isVisible != flare.isVisible {
                    flare.isVisible = isVisible
                    flare.fadeTime = time &- 1
                }
                let elapsed = Float(time &- flare.fadeTime) / 1000 * fade
                flare.drawIntensity = min(max(isVisible ? elapsed : 1 - elapsed, 0), 1)
                if flare.drawIntensity == 0 { continue }
                drawn.append(flare)
            }
            kept.append(flare)
        }
        flares = kept
        return (tested, drawn)
    }
}
