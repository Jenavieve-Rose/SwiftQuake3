// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// A small game folder and the registries over it, for drawing 2D frames in tests.
///
/// The folder holds one script with three materials and one image:
///
/// - `2d/solid` and `2d/other`: white, coloured and faded by the vertices, blended over what is drawn
///   (`GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA`).
/// - `2d/pair`: the image `gfx/pair.tga`, 2 × 1 texels, red on the left and green on the right, clamped to its
///   edge and not blended.
///
/// ```swift
/// let scene = try FrameScene()
/// var planner = scene.planner(milliseconds: 0)
/// ```
struct FrameScene {
    /// The script, as a game file holds it.
    static let script = """
        2d/solid
        {
        \tnopicmip
        \t{
        \t\tmap $whiteimage
        \t\tblendFunc GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA
        \t\trgbGen vertex
        \t\talphaGen vertex
        \t}
        }
        2d/other
        {
        \tnopicmip
        \t{
        \t\tmap $whiteimage
        \t\tblendFunc GL_SRC_ALPHA GL_ONE_MINUS_SRC_ALPHA
        \t\trgbGen vertex
        \t\talphaGen vertex
        \t}
        }
        2d/pair
        {
        \tnopicmip
        \tnomipmaps
        \t{
        \t\tclampMap gfx/pair.tga
        \t\trgbGen vertex
        \t}
        }

        """

    /// The folder, removed when the scene goes.
    let workspace: TemporaryWorkspace

    /// The materials, with `2d/solid`, `2d/other` and `2d/pair` registered.
    var registry: MaterialRegistry

    /// The handle of `2d/solid`.
    let solid: MaterialHandle

    /// The handle of `2d/other`.
    let other: MaterialHandle

    /// The handle of `2d/pair`.
    let pair: MaterialHandle

    /// Makes the folder and registers the materials.
    ///
    /// - Throws: The file system's or the registries' errors.
    init() throws {
        workspace = try TemporaryWorkspace()
        _ = try workspace.write(Data("unbindall\n".utf8), to: "data/baseq3/default.cfg")
        _ = try workspace.write(Data(Self.script.utf8), to: "data/baseq3/scripts/frame.shader")
        _ = try workspace.write(
            Data(Self.targa(width: 2, height: 1, rgb: [255, 0, 0, 0, 255, 0])), to: "data/baseq3/gfx/pair.tga")
        let assets = GameAssets(
            files: try GameFileSystem(
                folders: GameFolders(
                    data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))))
        let textures = try TextureRegistry(settings: TextureSettings(), assets: assets)
        registry = try MaterialRegistry(
            settings: MaterialSettings(), textures: textures, library: try assets.materials())
        solid = try registry.registerWithoutMipmaps("2d/solid")
        other = try registry.registerWithoutMipmaps("2d/other")
        pair = try registry.registerWithoutMipmaps("2d/pair")
    }

    /// Returns a planner over the registry whose clock always reads `milliseconds`.
    ///
    /// - Parameter milliseconds: The engine's time.
    /// - Returns: The planner, with an identity light of 1.
    func planner(milliseconds: Int = 0) -> FramePlanner {
        FramePlanner(registry: registry, identityLight: 1, milliseconds: { milliseconds })
    }

    /// Returns an uncompressed 24-bit TGA file whose rows are stored top first.
    ///
    /// - Parameters:
    ///   - width: The width in pixels.
    ///   - height: The height in pixels.
    ///   - rgb: Red, green and blue of each pixel, rows top first.
    /// - Returns: The file's bytes.
    static func targa(width: UInt8, height: UInt8, rgb: [UInt8]) -> [UInt8] {
        // Type 2, 24 bits, descriptor 0x20: rows from the top.
        var bytes: [UInt8] = [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, width, 0, height, 0, 24, 0x20]
        for index in stride(from: 0, to: rgb.count, by: 3) {
            bytes += [rgb[index + 2], rgb[index + 1], rgb[index]]
        }
        return bytes
    }
}

/// A renderer over an 8 × 8 surface, with everything it needs to draw the pictures of a ``FrameScene``.
///
/// ```swift
/// let stack = try FrameStack()
/// let pixels = try stack.draw([.setColour([1, 0, 0, 1])])
/// ```
struct FrameStack {
    /// The surface's width and height in pixels.
    static let side = 8

    /// The surface the frames are shown on.
    let surface: OffscreenSurface

    /// The renderer.
    let renderer: MetalRenderer

    /// The scene's textures on the GPU.
    let cache: TextureCache

    /// The frame encoder.
    let encoder: FrameEncoder

    /// The scene.
    var scene: FrameScene

    /// The back end's CPU half, kept from frame to frame like id's back end.
    var planner: FramePlanner

    /// The screenshot the last frame took, if it took one.
    var screenshot: Screenshot?

    /// Makes the stack and uploads the scene's textures and pipelines.
    ///
    /// - Throws: `EngineError` when the setup fails.
    init() throws {
        let device = try #require(GPUSupport.device)
        surface = try OffscreenSurface(device: device, size: PixelSize(width: Self.side, height: Self.side))
        renderer = try MetalRenderer(device: device, surface: surface)
        scene = try FrameScene()
        cache = try TextureCache(renderer: renderer)
        try cache.upload(scene.registry.takePendingUploads())
        let pipelines = try MaterialPipelines(renderer: renderer)
        try pipelines.prepare(scene.registry.takePendingPipelineKeys())
        encoder = try FrameEncoder(renderer: renderer, pipelines: pipelines)
        planner = scene.planner()
    }

    /// Draws one frame of commands, waits for it, and returns the surface's pixels.
    ///
    /// - Parameter commands: The commands; a swap is added at the end.
    /// - Returns: The pixels as red, green, blue, alpha, rows top first.
    /// - Throws: `EngineError` from planning or drawing.
    mutating func draw(_ commands: [RenderCommand]) throws -> [SIMD4<UInt8>] {
        let plan = try planner.plan(commands + [.swapBuffers])
        screenshot = try renderer.drawFrame(plan, encoder: encoder, textures: cache, registry: scene.registry.textures)
        try renderer.waitUntilIdle()
        let bytes = surface.readPixels()
        return stride(from: 0, to: bytes.count, by: 4).map {
            SIMD4(bytes[$0 + 2], bytes[$0 + 1], bytes[$0], bytes[$0 + 3])
        }
    }
}
