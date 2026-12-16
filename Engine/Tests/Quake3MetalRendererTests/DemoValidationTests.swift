// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Commands
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Client
@testable import Quake3MetalRenderer

/// T11.6: the retail demo `four.dm_68` played whole through the client into the Metal renderer, with flares and
/// volume shadows on.
///
/// The tests run with `MTL_DEBUG_LAYER=1` and `MTL_SHADER_VALIDATION=1` (`Scripts/verify.sh` and the scheme). The
/// debug layer stops the process at the first misuse of the API; shader validation reports through each command
/// buffer's feedback, which ``MetalRenderer`` keeps and throws from the next frame, so a demo that ends here drew
/// every frame without a validation message.
@Suite(
    "T11.6: a retail demo under Metal validation", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct DemoValidationTests {
    @Test("four.dm_68 plays to its end with every frame drawn and no validation message")
    func playsWholeDemo() throws {
        let probe = try MainMenuProbe(width: 640, height: 480)
        probe.scene.worldSettings.drawsFlares = true
        probe.scene.worldSettings.shadows = 2
        probe.client.shell.addCommandText("set cg_shadows 2\ndemo four.dm_68\n")
        var played = 0
        var hasStarted = false
        var middle: [UInt8] = []
        for frame in 0..<4_000 {
            try probe.client.shell.executeCommandBuffer()
            try probe.client.runFrame(milliseconds: 50)
            if let error = probe.scene.takeError() { throw error }
            if probe.client.connection.isPlayingDemo {
                hasStarted = true
                played += 1
            } else if hasStarted {
                break
            }
            if frame == 600 {
                try probe.scene.renderer.waitUntilIdle()
                let bytes = probe.surface.readPixels()
                middle = bytes
                for index in stride(from: 0, to: bytes.count, by: 4) {
                    middle[index] = bytes[index + 2]
                    middle[index + 2] = bytes[index]
                }
                try MainMenuCapture.save(middle, width: 640, height: 480, as: "demo-middle-port.tga")
            }
        }
        try probe.scene.renderer.waitUntilIdle()
        try probe.scene.renderer.faults.check()
        #expect(hasStarted && !probe.client.connection.isPlayingDemo, "the demo ended")
        #expect(played > 1_000, "frames played: \(played)")
        #expect(probe.scene.renderer.statistics.framesDrawn > played)
        // Half way through, the world filled the screen: few black pixels.
        let black = stride(from: 0, to: middle.count, by: 4).count { pixel in
            (0..<3).allSatisfy { middle[pixel + $0] < 8 }
        }
        #expect(!middle.isEmpty && black < middle.count / 4 / 4, "black pixels: \(black)")
    }
}
