// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Testing

@testable import Quake3MetalRenderer

/// The command list and the back end's batching (chunk 9.6), checked against id's `tr_cmds.c` and
/// `tr_backend.c` without a GPU.
@Suite("Frame planning")
struct FramePlannerTests {
    /// Returns a picture of a material over a rectangle, the whole image.
    ///
    /// - Parameters:
    ///   - material: The material.
    ///   - rectangle: The left, top, width and height.
    /// - Returns: The command.
    private func picture(_ material: MaterialHandle, _ rectangle: SIMD4<Float> = [0, 0, 8, 8]) -> RenderCommand {
        .stretchPicture(StretchPicture(material: material, rectangle: rectangle, textureCoordinates: [0, 0, 1, 1]))
    }

    @Test("The list keeps room for its end and drops what doesn't fit, as R_GetCommandBuffer")
    func listDropsWhenFull() {
        var list = RenderCommandList()
        let command = picture(MaterialHandle(rawValue: 0))
        var added = 0
        while list.add(command) { added += 1 }
        // (0x40000 − 4) / 40 pictures fit; the 20 bytes left take a colour exactly, then nothing more.
        #expect(added == 6553)
        let colourAdded = list.add(.setColour([1, 1, 1, 1]))
        let swapAdded = list.add(.swapBuffers)
        #expect(colourAdded)
        #expect(!swapAdded)
        #expect(list.used == RenderCommandList.capacity - 4)
        #expect(list.takeCommands().count == 6554)
        #expect(list.used == 0 && list.commands.isEmpty)
    }

    @Test("A picture is four corners and two triangles in id's order, with the colour as bytes")
    func pictureVertices() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let plan = try planner.plan([
            .setColour([1, 0.5, 0.25, 0.1]),
            .stretchPicture(
                StretchPicture(
                    material: scene.solid, rectangle: [2, 3, 4, 5], textureCoordinates: [0.1, 0.2, 0.7, 0.9])),
        ])
        #expect(plan.vertices.map { SIMD2($0.position.x, $0.position.y) } == [[2, 3], [6, 3], [6, 8], [2, 8]])
        #expect(plan.vertices.map(\.texture) == [[0.1, 0.2], [0.7, 0.2], [0.7, 0.9], [0.1, 0.9]])
        // 0.5 × 255 and 0.25 × 255 truncate to 127 and 63; 0.1 × 255 to 25.
        #expect(plan.vertices.allSatisfy { $0.colour == [255, 127, 63, 25] })
        #expect(plan.indices == [3, 0, 2, 2, 0, 1])
        #expect(plan.draws.count == 1)
        #expect(!plan.isShown)
    }

    @Test("A new material ends the batch; the same one goes on filling it")
    func batchesByMaterial() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let plan = try planner.plan([
            picture(scene.solid), picture(scene.solid), picture(scene.other), picture(scene.solid), .swapBuffers,
        ])
        #expect(plan.draws.map(\.material) == [scene.solid, scene.other, scene.solid])
        #expect(plan.draws.map(\.vertices) == [0..<8, 8..<12, 12..<16])
        #expect(plan.draws.map(\.indices) == [0..<12, 12..<18, 18..<24])
        #expect(plan.indices[12..<18] == [3, 0, 2, 2, 0, 1])
        #expect(plan.isShown)
    }

    @Test("A batch holds 249 pictures: the 250th would reach SHADER_MAX_VERTEXES")
    func batchOverflow() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let plan = try planner.plan(Array(repeating: picture(scene.solid), count: 500))
        #expect(plan.draws.map(\.vertices.count) == [996, 996, 8])
    }

    @Test("The colour stays from frame to frame, as backEnd.color2D")
    func colourPersists() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        _ = try planner.plan([.setColour([0, 1, 0, 1])])
        let plan = try planner.plan([picture(scene.solid)])
        #expect(plan.vertices.allSatisfy { $0.colour == [0, 255, 0, 255] })
    }

    @Test("A pass carries its stage's pipeline, texture and depth state")
    func passState() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let plan = try planner.plan([picture(scene.solid), picture(scene.pair)])
        let solid = try #require(plan.draws.first)
        #expect(solid.key == PipelineKey(sourceBlend: .sourceAlpha, destinationBlend: .oneMinusSourceAlpha))
        #expect(solid.texture0 == scene.registry.textures.builtIn.white)
        #expect(solid.texture1 == nil && solid.film == nil)
        let pair = try #require(plan.draws.last)
        #expect(pair.key == PipelineKey())
        #expect(pair.texture0 == scene.registry[scene.pair].stages[0].bundle.textures[0])
    }

    @Test("A vertex deform goes to the GPU with its batch's points; a sprite runs on the CPU first")
    func deformsSplit() throws {
        let scene = try FrameScene()
        var planner = scene.planner()
        let moved = try planner.plan([picture(scene.solid), picture(scene.moved), picture(scene.sprite)])
        #expect(moved.deforms.map(\.vertices) == [4..<8])
        #expect(moved.deforms.first?.program.stepCount == 1)
        // The plan keeps the points as they were; the kernel moves them.
        #expect(moved.vertices[4..<8].map(\.position.x) == [0, 8, 8, 0])
        // A 2D sprite faces the world's view: its corners are rebuilt around the quad's centre.
        #expect(moved.vertices[8..<12].map(\.position.x) != [0, 8, 8, 0])
        #expect(moved.notices.isEmpty)
    }
}
