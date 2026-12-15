// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Testing

@testable import Quake3MetalRenderer

/// Films' frames in the back end (chunk 9.6), without a GPU: the checks, uploads and quad of `RE_StretchRaw`, and
/// the uploads of `RE_UploadCinematic`.
@Suite("Cinematic planning")
struct CinematicPlanTests {
    /// Returns a frame of a film filled with one byte.
    ///
    /// - Parameters:
    ///   - columns: The width.
    ///   - rows: The height.
    ///   - client: The film.
    ///   - isDirty: Whether the pixels are new.
    ///   - fill: The byte every texel channel holds.
    /// - Returns: The frame.
    static func frame(_ columns: Int, _ rows: Int, client: Int = 0, isDirty: Bool = true, fill: UInt8 = 0)
        -> CinematicFrame
    {
        CinematicFrame(
            columns: columns, rows: rows, pixels: Array(repeating: fill, count: columns * rows * 4), client: client,
            isDirty: isDirty)
    }

    @Test("A side that isn't a power of 2 stops the game with id's message")
    func powerOfTwo() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        #expect(throws: EngineError.drop("Draw_StretchRaw: size not a power of 2: 48 by 32")) {
            try planner.plan([.stretchRaw(rectangle: [0, 0, 8, 8], frame: Self.frame(48, 32))])
        }
    }

    @Test("The quad's texture coordinates stay half a texel inside, coloured by the light scale")
    func rawQuad() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let plan = try planner.plan([.stretchRaw(rectangle: [1, 2, 3, 4], frame: Self.frame(4, 2))])
        #expect(plan.vertices.map { SIMD2($0.position.x, $0.position.y) } == [[1, 2], [4, 2], [4, 6], [1, 6]])
        #expect(plan.vertices.map(\.texture) == [[0.125, 0.25], [0.875, 0.25], [0.875, 0.75], [0.125, 0.75]])
        let draw = try #require(plan.draws.first)
        #expect(draw.texture0 == scene.registry.textures.builtIn.scratch[0])
        #expect(draw.key == FramePlanner.rawKey && draw.depthTest == .disabled)
        #expect(plan.uploads.map(\.beforeDraw) == [0])
    }

    @Test("A film's frame is copied when its size changes or it is dirty, and nowhere else")
    func uploadsWhenNeeded() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let first = try planner.plan([
            .uploadCinematic(Self.frame(16, 16, isDirty: false)),
            .uploadCinematic(Self.frame(32, 16, isDirty: false)),
            .uploadCinematic(Self.frame(32, 16, isDirty: false)),
            .uploadCinematic(Self.frame(32, 16, isDirty: true)),
            .uploadCinematic(Self.frame(16, 16, client: 1, isDirty: false)),
        ])
        // The scratch images start at 16 × 16: only the new size and the dirty frame are copied.
        #expect(first.uploads.map { SIMD2($0.frame.columns, $0.frame.rows) } == [[32, 16], [32, 16]])
        #expect(first.uploads.map(\.frame.isDirty) == [false, true])
        let second = try planner.plan([.uploadCinematic(Self.frame(32, 16, isDirty: false))])
        #expect(second.uploads.isEmpty)
    }

    @Test("A raw frame is drawn before the open batch, which later pictures join; uploads keep their place")
    func ordering() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let picture = RenderCommand.stretchPicture(
            StretchPicture(material: scene.solid, rectangle: [0, 0, 8, 8], textureCoordinates: [0, 0, 1, 1]))
        let plan = try planner.plan([
            picture, .stretchRaw(rectangle: [0, 0, 8, 8], frame: Self.frame(2, 2)), picture, picture,
            .uploadCinematic(Self.frame(4, 4, client: 2)),
        ])
        #expect(plan.draws.map(\.material) == [scene.registry.defaultMaterial, scene.solid])
        #expect(plan.draws.map(\.vertices.count) == [4, 12])
        #expect(plan.uploads.map(\.beforeDraw) == [0, 1])
    }

    @Test("A frame whose pixels don't fill it, or a film without a texture, stops the game")
    func badFrames() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        var short = Self.frame(4, 4)
        short.pixels.removeLast()
        #expect(throws: EngineError.self) { try planner.plan([.uploadCinematic(short)]) }
        #expect(throws: EngineError.self) { try planner.plan([.uploadCinematic(Self.frame(4, 4, client: 32))]) }
    }
}
