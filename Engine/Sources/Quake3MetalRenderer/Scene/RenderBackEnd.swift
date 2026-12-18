// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
public import Quake3FileSystem
import Quake3Foundation
import Synchronization

/// The actor that runs the renderer's back end when it is pipelined (`r_smp 1`, design doc D-11).
///
/// It has a serial queue of its own, so a frame's encoding runs on its own thread while the client builds the
/// next frame. Only ``RenderBackEnd`` sends it work.
///
/// ```swift
/// Task { @RenderActor in try frame.draw() }
/// ```
@globalActor
public actor RenderActor {
    /// The one render actor.
    public static let shared = RenderActor()

    /// The queue the actor's work runs on.
    private let queue = DispatchSerialQueue(label: "SwiftQuake3.render", qos: .userInteractive)

    /// The actor's executor: ``queue``.
    ///
    /// The queue is a stored constant of the actor, so it outlives every job the executor runs; that is what
    /// `asUnownedSerialExecutor()` needs.
    public nonisolated var unownedExecutor: UnownedSerialExecutor { unsafe queue.asUnownedSerialExecutor() }
}

/// The back half of one frame: its plan and the objects that turn it into GPU work (`RB_ExecuteRenderCommands`).
///
/// ``MetalSceneRenderer`` makes one when a frame ends and either draws it at once or, pipelined, hands it to the
/// ``RenderActor``. The renderer, the encoder and the texture cache aren't `Sendable`: the scene renderer
/// promises not to touch them until ``RenderBackEnd/wait()`` says the frame is done, as id's front end waited
/// for its render thread before touching the back end's state (`R_SyncRenderThread`, `tr_init.c`). That promise
/// is what the unchecked conformance rests on.
///
/// ```swift
/// let frame = unsafe BackEndFrame(renderer: renderer, encoder: encoder, cache: cache, plan: plan,
///                                 registry: materials.textures, files: assets.files)
/// try unsafe frame.draw()
/// ```
@unsafe
struct BackEndFrame: @unsafe @unchecked Sendable {
    /// The device's renderer, which encodes and submits the frame.
    let renderer: MetalRenderer

    /// The frame encoder.
    let encoder: FrameEncoder

    /// The textures the frame samples.
    let cache: TextureCache

    /// The frame's passes.
    let plan: FramePlan

    /// The textures' entries and filter mode, as the frame was planned.
    let registry: TextureRegistry

    /// Where a screenshot the frame takes is written.
    let files: GameFileSystem

    /// Encodes and submits the frame, and writes the screenshot it takes, if any.
    ///
    /// The frame drains its own autorelease pool, as ``MetalSceneRenderer/endFrame()`` does.
    ///
    /// - Throws: `EngineError.fatal` when the GPU failed or the frame can't be encoded, and the file system's
    ///   error when a screenshot can't be made.
    func draw() throws(EngineError) {
        let result = autoreleasepool { () -> Result<Void, EngineError> in
            do throws(EngineError) {
                let shot = try unsafe renderer.drawFrame(
                    plan, encoder: encoder, textures: cache, registry: registry)
                if let shot {
                    let mappings = unsafe registry.mappings
                    let file = try shot.file(gammaTable: mappings.gammaTable, overbrightBits: mappings.overbrightBits)
                    unsafe files.save(file, to: shot.request.path)
                }
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try result.get()
    }
}

/// Runs frames' back halves on the ``RenderActor`` one at a time, and lets the front end wait for the last
/// (`GLimp_FrontEndSleep`, `R_SyncRenderThread`).
///
/// ``MetalSceneRenderer`` owns one. It calls `start(_:)` with a frame, planned or not, goes on with the next frame's game and
/// front end, and calls ``wait()`` before it next touches the back end's objects: at the end of the next frame,
/// at a registration, a resize, a gamma change and shutdown. A failure of the back end comes out of that wait, a
/// frame later than it would without the pipeline.
///
/// ```swift
/// if let error = backEnd.wait() { pendingError = error }
/// unsafe backEnd.start(frame)
/// ```
@safe
final class RenderBackEnd: Sendable {
    /// The last frame's failure, kept until ``wait()`` takes it.
    private let failure = Mutex<EngineError?>(nil)

    /// Signalled once when each started frame is done.
    private let finished = DispatchSemaphore(value: 0)

    /// What the last frame planned on the render actor handed back, kept until ``takePlanned()`` takes it.
    private let planned = unsafe Mutex<PlannedFrame?>(nil)

    /// Starts a frame's back half on the render actor.
    ///
    /// - Precondition: The frame before it was waited for: each start is followed by one ``wait()``.
    /// - Parameter frame: The frame.
    func start(_ frame: BackEndFrame) {
        Task { @RenderActor in
            do throws(EngineError) {
                try unsafe frame.draw()
            } catch {
                failure.withLock { $0 = $0 ?? error }
            }
            finished.signal()
        }
    }

    /// Starts a frame's planning and drawing on the render actor.
    ///
    /// - Precondition: The frame before it was waited for: each start is followed by one ``wait()``.
    /// - Parameter frame: The frame, with the scene renderer's planner.
    func start(_ frame: UnplannedFrame) {
        Task { @RenderActor in
            let result = unsafe frame.planAndDraw()
            if let error = unsafe result.error { failure.withLock { $0 = $0 ?? error } }
            unsafe planned.withLock { unsafe $0 = unsafe result }
            finished.signal()
        }
    }

    /// Returns what the last frame planned on the render actor handed back, and forgets it.
    ///
    /// Call it after ``wait()``.
    ///
    /// - Returns: The planner and the plan's notices, or `nil` when the last frame was planned by the caller.
    func takePlanned() -> PlannedFrame? {
        unsafe planned.withLock { planned in
            defer { unsafe planned = nil }
            return unsafe planned
        }
    }

    /// Waits for the started frame to be done and returns its failure, if any.
    ///
    /// - Returns: The error the frame's back half threw, or `nil`.
    func wait() -> EngineError? {
        finished.wait()
        return failure.withLock { failure in
            defer { failure = nil }
            return failure
        }
    }
}
