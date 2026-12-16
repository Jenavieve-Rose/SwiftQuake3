// SPDX-License-Identifier: GPL-2.0-or-later
import Metal
import Quake3Assets
import Quake3Client
import Quake3FileSystem
import Quake3Host
import Quake3MetalRenderer
import Quake3Networking
import Quake3TestSupport
import Testing

/// The GPU the host's Metal tests draw on.
enum HostGPU {
    /// The GPU, or `nil` on a machine without Metal 4.
    static let device: (any MTLDevice)? = try? MetalRenderer.makeDevice()
}

/// T13.7: the scripted session of T13.4 with `com_parallel` 0 and 1 and `r_smp` 0 and 1, on the Metal renderer.
@Suite(
    "T13.7: the session in every threading mode", .tags(.retailData, .gpu),
    .enabled(if: RetailData.isAvailable && HostGPU.device != nil, "Needs retail data and a Metal 4 GPU"))
@ClientActor
struct ParallelModesTests {
    @Test("The player's state is the same in every mode, frame by frame")
    func sameInEveryMode() async throws {
        var runs: [(String, [PlayerState])] = []
        for parallel in [0, 1] {
            for pipelined in [false, true] {
                let states = try await Self.play(parallel: parallel, pipelined: pipelined)
                runs.append(("com_parallel \(parallel), r_smp \(pipelined ? 1 : 0)", states))
            }
        }
        let (_, reference) = try #require(runs.first)
        #expect(reference.count > 400)
        for (mode, states) in runs.dropFirst() {
            #expect(states.count == reference.count, "\(mode)")
            let first = zip(states, reference).enumerated().first { $0.element.0 != $0.element.1 }?.offset
            #expect(first == nil, "\(mode) differs at frame \(first ?? -1)")
        }
    }

    /// Plays T13.4's script on a host whose renderer is Metal over an offscreen surface.
    ///
    /// - Parameters:
    ///   - parallel: `com_parallel`, which the server's frame and the renderer's front end read.
    ///   - pipelined: Whether the renderer's back end runs on the render actor (`r_smp`).
    /// - Returns: The player's state after every frame.
    /// - Throws: An error when the renderer can't be made or the session can't start.
    static func play(parallel: Int, pipelined: Bool) async throws -> [PlayerState] {
        let device = try #require(HostGPU.device)
        let session = try await HostSession.start(
            commandLine: "+set com_parallel \(parallel) " + ScriptedSessionTests.commandLine
        ) { files in
            let surface = try OffscreenSurface(device: device, size: PixelSize(width: 320, height: 240))
            let scene = try MetalSceneRenderer(
                renderer: try MetalRenderer(device: device, surface: surface), assets: GameAssets(files: files),
                milliseconds: { 0 })
            scene.isPipelined = pipelined
            scene.worldSettings.isParallel = parallel != 0
            return scene
        }
        return try await ScriptedSessionTests.play(session)
    }
}
