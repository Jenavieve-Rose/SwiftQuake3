// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Metal
import Quake3Assets
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// The client's renderer on Metal (chunk 9.6): registration, the 2D calls, errors, screenshots and shutdown, through
/// the `SceneRenderer` calls the client makes.
@Suite("Metal scene renderer", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct MetalSceneRendererTests {
    /// The game folder of a ``FrameScene`` with a ``MetalSceneRenderer`` over an 8 × 8 offscreen surface,
    /// without overbright bits.
    private struct Stack {
        /// The folder, removed when the stack goes.
        let workspace: TemporaryWorkspace

        /// The surface.
        let surface: OffscreenSurface

        /// The renderer under test.
        let scene: MetalSceneRenderer

        /// The folder screenshots are saved in.
        var savedGame: URL { workspace.root.appending(path: "home/baseq3") }

        /// Makes the folder, the surface and the renderer, its clock stopped at 0.
        ///
        /// - Throws: The file system's or the renderer's errors.
        init() throws {
            workspace = try TemporaryWorkspace()
            _ = try workspace.write(Data("unbindall\n".utf8), to: "data/baseq3/default.cfg")
            _ = try workspace.write(Data(FrameScene.script.utf8), to: "data/baseq3/scripts/frame.shader")
            _ = try workspace.write(
                Data(FrameScene.targa(width: 2, height: 1, rgb: [255, 0, 0, 0, 255, 0])), to: "data/baseq3/gfx/pair.tga"
            )
            let assets = GameAssets(
                files: try GameFileSystem(
                    folders: GameFolders(
                        data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))))
            let device = try #require(GPUSupport.device)
            surface = try OffscreenSurface(
                device: device, size: PixelSize(width: FrameStack.side, height: FrameStack.side))
            scene = try MetalSceneRenderer(
                renderer: try MetalRenderer(device: device, surface: surface), assets: assets, milliseconds: { 0 })
            // Full light: the display's ramp, which undoes overbright's halving, is the final pass of chunk 10.7.
            scene.textureSettings.overBrightBits = 0
        }

        /// Returns the surface's pixels as red, green, blue and alpha, after the GPU has finished.
        ///
        /// - Returns: The pixels, rows top first.
        /// - Throws: `EngineError` when the GPU failed.
        func pixels() throws -> [SIMD4<UInt8>] {
            try scene.renderer.waitUntilIdle()
            let bytes = surface.readPixels()
            return stride(from: 0, to: bytes.count, by: 4).map {
                SIMD4(bytes[$0 + 2], bytes[$0 + 1], bytes[$0], bytes[$0 + 3])
            }
        }

        /// Draws one frame: a picture of a material over the whole surface in a colour.
        ///
        /// - Parameters:
        ///   - shader: The material's handle.
        ///   - colour: The colour, or `nil` for white.
        func drawFrame(_ shader: Int32, colour: SIMD4<Float>?) {
            scene.beginFrame(stereoFrame: 0)
            scene.setColour(colour)
            scene.drawStretchPicture(
                x: 0, y: 0, width: 8, height: 8, textureCoordinates: [0, 0, 1, 1], shader: shader)
            scene.endFrame()
        }
    }

    @Test("Registration reports the surface; a registered material draws, and nothing draws before registration")
    func registersAndDraws() throws {
        let stack = try Stack()
        stack.drawFrame(1, colour: [0, 1, 0, 1])
        #expect(stack.scene.renderer.statistics.framesDrawn == 0)
        let configuration = stack.scene.beginRegistration()
        #expect(configuration.width == 8 && configuration.height == 8)
        #expect(stack.scene.isRegistered)
        let solid = stack.scene.registerShader("2d/solid", hasMipmaps: false)
        #expect(solid > 0)
        #expect(stack.scene.registerShader("2d/solid", hasMipmaps: false) == solid)
        stack.drawFrame(solid, colour: [0, 0, 1, 1])
        #expect(try stack.pixels().allSatisfy { $0 == [0, 0, 255, 255] })
        stack.drawFrame(solid, colour: nil)
        #expect(try stack.pixels().allSatisfy { $0 == [255, 255, 255, 255] })
        #expect(stack.scene.takeError() == nil)
    }

    @Test("Pipelined (r_smp 1), frames draw on the render actor the same pictures, and a sync brings each out")
    func pipelinedFrames() throws {
        let stack = try Stack()
        stack.scene.isPipelined = true
        _ = stack.scene.beginRegistration()
        let solid = stack.scene.registerShader("2d/solid", hasMipmaps: false)
        let colours: [SIMD4<Float>] = [[1, 0, 0, 1], [0, 1, 0, 1], [0, 0, 1, 1]]
        for colour in colours {
            stack.drawFrame(solid, colour: colour)
            stack.scene.syncBackEnd()
            let expected = SIMD4<UInt8>(colour * 255)
            #expect(try stack.pixels().allSatisfy { $0 == expected })
        }
        for _ in 0..<20 { stack.drawFrame(solid, colour: nil) }
        stack.scene.syncBackEnd()
        #expect(stack.scene.renderer.statistics.framesDrawn == 23)
        #expect(try stack.pixels().allSatisfy { $0 == [255, 255, 255, 255] })
        stack.scene.shutdown(destroyingWindow: false)
        #expect(!stack.scene.isBackEndBusy)
        #expect(stack.scene.takeError() == nil)
    }

    @Test("A handle out of range draws the default material and says so, as R_GetShaderByHandle")
    func handleOutOfRange() throws {
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        _ = stack.scene.takeNotices()
        stack.drawFrame(9999, colour: nil)
        #expect(stack.scene.takeNotices().map(\.text) == ["R_GetShaderByHandle: out of range hShader '9999'\n"])
        #expect(stack.scene.takeError() == nil)
    }

    @Test("Errors are kept for the client: stereo, and a raw frame whose side isn't a power of 2")
    func errors() throws {
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        stack.scene.beginFrame(stereoFrame: 1)
        #expect(stack.scene.takeError() == .fatal("RE_BeginFrame: Stereo is disabled, but stereoFrame was 1"))
        stack.scene.beginFrame(stereoFrame: 0)
        stack.scene.drawStretchRaw(
            rectangle: [0, 0, 8, 8], columns: 3, rows: 4, pixels: Array(repeating: 0, count: 48), client: 0,
            isDirty: true)
        stack.scene.endFrame()
        #expect(stack.scene.takeError() == .drop("Draw_StretchRaw: size not a power of 2: 3 by 4"))
        #expect(stack.scene.takeError() == nil)
        // The next frame draws again.
        stack.drawFrame(stack.scene.registerShader("2d/solid", hasMipmaps: false), colour: [1, 0, 0, 1])
        #expect(try stack.pixels()[0] == [255, 0, 0, 255])
    }

    @Test("Screenshots are numbered, named or silent, and saved as id's files")
    func screenshots() throws {
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        let solid = stack.scene.registerShader("2d/solid", hasMipmaps: false)
        _ = stack.scene.takeNotices()
        stack.drawFrame(solid, colour: [1, 0, 0, 1])
        stack.scene.screenshot(arguments: [], format: .targa)
        stack.scene.screenshot(arguments: ["named"], format: .targa)
        stack.drawFrame(solid, colour: [0, 1, 0, 1])
        stack.scene.screenshot(arguments: ["silent"], format: .targa)
        stack.scene.screenshot(arguments: [], format: .jpeg)
        stack.drawFrame(solid, colour: [0, 0, 1, 1])
        #expect(
            stack.scene.takeNotices().map(\.text) == [
                "Wrote screenshots/shot0000.tga\n", "Wrote screenshots/named.tga\n",
                "Wrote screenshots/shot0000.jpg\n",
            ])
        // The commands fall at the start of the next frame, so they read the frame before. Two screenshots in a
        // frame shared id's one name buffer, so only the last one's file is left: `named.tga`, of the red frame,
        // and `shot0000.jpg`, of the green one; `shot0000.tga` and `shot0001.tga` were never written.
        let named = try [UInt8](Data(contentsOf: stack.savedGame.appending(path: "screenshots/named.tga")))
        #expect(named.count == 18 + 8 * 8 * 3)
        #expect(Array(named[18..<21]) == [0, 0, 255])
        for unwritten in ["shot0000.tga", "shot0001.tga"] {
            #expect(
                !FileManager.default.fileExists(
                    atPath: stack.savedGame.appending(path: "screenshots/\(unwritten)").path()))
        }
        let jpeg = try [UInt8](Data(contentsOf: stack.savedGame.appending(path: "screenshots/shot0000.jpg")))
        #expect(Array(jpeg.prefix(2)) == [0xFF, 0xD8])
    }

    @Test("With overbright bits 2D draws at the light scale; the final pass and the screenshot put the ramp back")
    func overbrightScreenshot() throws {
        let stack = try Stack()
        stack.scene.textureSettings.overBrightBits = 1
        _ = stack.scene.beginRegistration()
        let solid = stack.scene.registerShader("2d/solid", hasMipmaps: false)
        stack.drawFrame(solid, colour: [1, 0, 0, 1])
        // The frame holds 127; the final pass shows it through the display's ramp, shifted left by one bit.
        #expect(try stack.pixels()[0] == [254, 0, 0, 255])
        stack.scene.screenshot(arguments: ["bright"], format: .targa)
        stack.drawFrame(solid, colour: [1, 0, 0, 1])
        let file = try [UInt8](Data(contentsOf: stack.savedGame.appending(path: "screenshots/bright.tga")))
        // 127 shifted left by one bit.
        #expect(Array(file[18..<21]) == [0, 0, 254])
    }

    @Test("Numbered names skip files that exist, and id's names for out-of-range numbers")
    func screenshotNames() throws {
        #expect(MetalSceneRenderer.screenshotPath(7, suffix: "tga") == "screenshots/shot0007.tga")
        #expect(MetalSceneRenderer.screenshotPath(-1, suffix: "jpg") == "screenshots/shot9999.jpg")
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        _ = stack.scene.takeNotices()
        for number in 0..<3 {
            _ = try stack.workspace.write(Data([0]), to: "home/baseq3/screenshots/shot000\(number).tga")
        }
        stack.scene.screenshot(arguments: [], format: .targa)
        #expect(stack.scene.takeNotices().map(\.text) == ["Wrote screenshots/shot0003.tga\n"])
    }

    @Test("Shutdown lets every texture go; drawing stops until the next registration, which starts again")
    func shutdownReleases() throws {
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        let pair = stack.scene.registerShader("2d/pair", hasMipmaps: false)
        stack.drawFrame(pair, colour: nil)
        #expect(stack.scene.cache.textures.contains { $0 != nil })
        stack.scene.shutdown(destroyingWindow: false)
        #expect(!stack.scene.isRegistered)
        #expect(stack.scene.cache.textures.isEmpty && stack.scene.materials == nil)
        #expect(stack.scene.registerShader("2d/pair", hasMipmaps: false) == 0)
        stack.drawFrame(pair, colour: nil)
        #expect(stack.scene.renderer.statistics.framesDrawn == 1)
        _ = stack.scene.beginRegistration()
        #expect(stack.scene.registerShader("2d/pair", hasMipmaps: false) == pair)
        stack.drawFrame(pair, colour: nil)
        #expect(try stack.pixels()[0] == [255, 0, 0, 255])
        #expect(stack.scene.takeError() == nil)
    }

    @Test("A font size without a file gives nil, and id's message")
    func missingFont() throws {
        let stack = try Stack()
        _ = stack.scene.beginRegistration()
        _ = stack.scene.takeNotices()
        #expect(stack.scene.registerFont(named: "fonts/arial", pointSize: 16) == nil)
        #expect(stack.scene.takeNotices().map(\.text) == ["RE_RegisterFont: FreeType code not available\n"])
    }
}
