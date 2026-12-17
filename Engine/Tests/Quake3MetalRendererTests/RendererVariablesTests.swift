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

/// 13.6: the renderer's console variables and commands (`R_Register`, `tr_init.c`): id's names, defaults and
/// flags, latched variables read at the next registration and the rest at the next frame.
@Suite("Renderer variables", .tags(.gpu), .enabled(if: GPUSupport.device != nil, "Needs a Metal 4 GPU"))
struct RendererVariablesTests {
    /// A client whose renderer is a ``MetalSceneRenderer`` over an 8 × 8 offscreen surface, attached and
    /// registered once, over a temporary game folder.
    private struct Rig {
        /// The folder, removed when the rig goes.
        let workspace: TemporaryWorkspace

        /// The renderer under test.
        let scene: MetalSceneRenderer

        /// The client whose console holds the variables.
        let client: GameClient

        /// Makes the folder, the renderer and the client, attaches the renderer and begins its first
        /// registration.
        ///
        /// - Parameter isRetail: Whether the folder links the retail archives rather than holding only a
        ///   `default.cfg`.
        /// - Throws: The file system's, the renderer's or the console's errors.
        init(isRetail: Bool = false) throws {
            workspace = try TemporaryWorkspace()
            let folders: GameFolders
            if isRetail {
                folders = try workspace.linkRetailArchives()
            } else {
                _ = try workspace.write(Data("unbindall\n".utf8), to: "data/baseq3/default.cfg")
                folders = GameFolders(
                    data: workspace.root.appending(path: "data"), saved: workspace.root.appending(path: "home"))
            }
            let files = try GameFileSystem(folders: folders)
            let device = try #require(GPUSupport.device)
            let surface = try OffscreenSurface(
                device: device, size: PixelSize(width: FrameStack.side, height: FrameStack.side))
            scene = try MetalSceneRenderer(
                renderer: try MetalRenderer(device: device, surface: surface), assets: GameAssets(files: files),
                milliseconds: { 0 })
            client = GameClient(
                files: files, renderer: scene, sound: RecordingSoundSystem(files: files, recording: CallRecording()))
            try scene.attach(to: client)
            _ = scene.beginRegistration()
        }

        /// Sets a variable as the player would from the console, so latched variables wait.
        ///
        /// - Parameters:
        ///   - name: The variable's name.
        ///   - value: The new value.
        /// - Throws: `EngineError` when the console is full.
        func set(_ name: String, _ value: String) throws {
            try client.variables.set(name, to: value, by: .player)
        }

        /// Runs a console command and returns what it printed.
        ///
        /// - Parameter line: The command line.
        /// - Returns: The text printed.
        /// - Throws: `EngineError` from the command.
        func run(_ line: String) throws -> String {
            _ = client.takeOutput()
            var shell = client
            try shell.executeNow(line)
            return client.takeOutput()
        }
    }

    @Test("attaching makes every variable R_Register makes, with id's defaults and flags")
    func attachingRegistersIdsVariables() throws {
        let rig = try Rig()
        // R_Register's 97 Cvar_Get calls, less the four that are the other side of an #ifdef, ioquake3's three
        // for anisotropy and multisampling (doc D-20), off as there, and r_fog, r_fogShadowLights and r_fogHaze (doc
        // D-21), 0 for id's fog.
        #expect(MetalSceneRenderer.rendererVariables.count == 99)
        let names = MetalSceneRenderer.rendererVariables.map(\.name)
        #expect(Set(names).count == names.count)
        let expected: [(String, String, ConsoleVariableFlags)] = [
            ("r_picmip", "1", [.archive, .latched]), ("r_colorMipLevels", "0", .latched),
            ("r_vertexLight", "0", [.archive, .latched]), ("r_fullbright", "0", [.latched, .cheat]),
            ("r_intensity", "1", .latched), ("r_gamma", "1", .archive), ("r_znear", "4", .cheat),
            ("r_textureMode", "GL_LINEAR_MIPMAP_NEAREST", .archive), ("r_showImages", "0", .temporary),
            ("r_uifullscreen", "0", []), ("r_fog", "0", [.archive, .latched]),
            ("r_fogShadowLights", "4", [.archive, .latched]), ("r_fogHaze", "0", [.archive, .latched]),
            ("cg_shadows", "1", []),
            ("r_maxpolys", "600", []),
            ("r_offsetunits", "-2", .cheat), ("r_glDriver", "libGL.so.1", [.archive, .latched]),
            ("r_ext_texture_filter_anisotropic", "0", [.archive, .latched]),
            ("r_ext_max_anisotropy", "2", [.archive, .latched]), ("r_ext_multisample", "0", [.archive, .latched]),
        ]
        for (name, value, flags) in expected {
            let variable = try #require(rig.client.variables[name], "\(name) is missing")
            #expect(variable.value == value, "\(name)")
            #expect(variable.resetValue == value, "\(name)")
            #expect(variable.flags == flags, "\(name)")
        }
    }

    @Test("a latched change waits for the next registration")
    func latchedChangeWaitsForRegistration() throws {
        let rig = try Rig()
        #expect(rig.scene.textureSettings.picmip == 1)
        try rig.set("r_picmip", "2")
        try rig.set("r_vertexLight", "1")
        #expect(rig.client.variables.string("r_picmip") == "1")
        rig.scene.beginFrame(stereoFrame: 0)
        rig.scene.endFrame()
        #expect(rig.scene.textureSettings.picmip == 1)
        #expect(rig.scene.materials?.textures.settings.picmip == 1)
        #expect(!rig.scene.materialSettings.usesVertexLighting)
        _ = rig.scene.beginRegistration()
        #expect(rig.client.variables.string("r_picmip") == "2")
        #expect(rig.scene.textureSettings.picmip == 2)
        #expect(rig.scene.materials?.textures.settings.picmip == 2)
        #expect(rig.scene.materialSettings.usesVertexLighting)
        #expect(rig.scene.worldSettings.usesVertexLighting)
        #expect(rig.scene.takeError() == nil)
    }

    @Test("a per-frame change takes effect at the next frame")
    func frameChangeTakesEffectAtNextFrame() throws {
        let rig = try Rig()
        try rig.set("r_gamma", "1.5")
        try rig.set("r_fastsky", "1")
        try rig.set("r_lodbias", "2")
        #expect(rig.scene.textureSettings.gamma == 1)
        #expect(!rig.scene.worldSettings.usesFastSky)
        rig.scene.beginFrame(stereoFrame: 0)
        #expect(rig.scene.textureSettings.gamma == 1.5)
        #expect(rig.scene.rampGamma == 1.5)
        #expect(rig.scene.worldSettings.usesFastSky)
        #expect(rig.scene.worldSettings.lodBias == 2)
        rig.scene.endFrame()
        try rig.set("r_gamma", "5")
        rig.scene.beginFrame(stereoFrame: 0)
        rig.scene.endFrame()
        #expect(rig.client.variables.string("r_gamma") == "3.0")
        #expect(rig.scene.textureSettings.gamma == 3)
        #expect(rig.scene.takeError() == nil)
    }

    @Test("r_textureMode changes the filter at the next frame, and a bad name is refused")
    func textureModeChangesAtNextFrame() throws {
        let rig = try Rig()
        try rig.set("r_textureMode", "gl_nearest")
        rig.scene.beginFrame(stereoFrame: 0)
        rig.scene.endFrame()
        #expect(rig.scene.materials?.textures.textureMode == .nearest)
        _ = rig.scene.takeNotices()
        try rig.set("r_textureMode", "GL_FUZZY")
        rig.scene.beginFrame(stereoFrame: 0)
        rig.scene.endFrame()
        #expect(rig.scene.materials?.textures.textureMode == .nearest)
        #expect(rig.scene.takeNotices().contains(ConsoleNotice("bad filter name\n")))
    }

    @Test("a registration holds r_picmip, r_displayRefresh and r_znear in id's ranges, with id's warnings")
    func registrationHoldsRanges() throws {
        let rig = try Rig()
        _ = rig.scene.takeNotices()
        try rig.set("r_picmip", "20")
        try rig.set("r_znear", "0")
        // id compares `(int)value` with `atoi`, which differ for an exponent but not a fraction.
        try rig.set("r_displayRefresh", "5e1")
        _ = rig.scene.beginRegistration()
        let notices = rig.scene.takeNotices().map(\.text)
        #expect(notices.contains("WARNING: cvar 'r_picmip' out of range (20.000000 > 16.000000)\n"))
        #expect(notices.contains("WARNING: cvar 'r_displayRefresh' must be integral (50.000000)\n"))
        #expect(notices.contains("WARNING: cvar 'r_znear' out of range (0.000000 < 0.001000)\n"))
        #expect(rig.client.variables.string("r_picmip") == "16.000000")
        #expect(rig.scene.textureSettings.picmip == 16)
        #expect(rig.client.variables.string("r_displayRefresh") == "5")
        #expect(rig.client.variables.string("r_znear") == "0.001000")
        #expect(rig.scene.worldSettings.nearDistance == 0.001)
    }

    @Test("id's renderer commands print their lists")
    func commandsPrint() throws {
        let rig = try Rig()
        let images = try rig.run("imagelist")
        #expect(images.hasPrefix("\n      -w-- -h-- -mm- -TMU- -if-- wrap --name-------\n"))
        #expect(images.contains(" *white\n"))
        let materials = try rig.run("shaderlist")
        #expect(materials.contains(": <default>\n"))
        #expect(materials.hasSuffix(" total shaders\n------------------\n"))
        let skins = "------------------\n  0:<default skin>\n        = <default>\n------------------\n"
        #expect(try rig.run("skinlist") == skins)
        #expect(try rig.run("modellist") == "       0 : Total models\n")
        #expect(try rig.run("modelist").contains("Mode 11: 856x480 (wide)\n"))
        let information = try rig.run("gfxinfo")
        #expect(information.hasPrefix("\nGL_VENDOR: Apple\n"))
        #expect(information.contains("MODE: 3, 8 x 8 fullscreen hz:60\n"))
        #expect(information.contains("picmip: 1\n"))
    }

    @Test(
        "modellist gives each model its files' size and its distinct levels",
        .enabled(if: RetailData.isAvailable, "Needs the retail data"))
    func modelListCountsLevels() throws {
        let rig = try Rig(isRetail: true)
        let name = "models/players/sarge/lower.md3"
        #expect(rig.scene.registerModel(name) > 0)
        var size = 0
        for path in [name, "models/players/sarge/lower_1.md3", "models/players/sarge/lower_2.md3"] {
            size += try #require(try rig.client.files.contents(of: path)).count
        }
        let size8 = size.paddedText(width: 8)
        #expect(try rig.run("modellist") == "\(size8) : (3) \(name)\n\(size8) : Total models\n")
    }
}
