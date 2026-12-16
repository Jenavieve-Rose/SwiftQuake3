// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_init.c` (`R_ModeList_f`, `GfxInfo_f`,
// `r_vidModes`), `tr_image.c` (`R_ImageList_f`, `R_SkinList_f`), `tr_shader.c` (`R_ShaderList_f`) and `tr_model.c`
// (`R_Modellist_f`).
import Quake3Client
import Quake3Commands
import Quake3Foundation

extension MetalSceneRenderer {
    /// id's display modes, which `r_mode` numbers and `modelist` prints (`r_vidModes`, `tr_init.c`).
    ///
    /// `r_mode -1` asks for `r_customwidth` × `r_customheight` instead. The window belongs to the app, which
    /// chooses its size; the renderer draws at whatever size its surface has.
    static let videoModes: [(description: String, width: Int, height: Int)] = [
        ("Mode  0: 320x240", 320, 240), ("Mode  1: 400x300", 400, 300), ("Mode  2: 512x384", 512, 384),
        ("Mode  3: 640x480", 640, 480), ("Mode  4: 800x600", 800, 600), ("Mode  5: 960x720", 960, 720),
        ("Mode  6: 1024x768", 1024, 768), ("Mode  7: 1152x864", 1152, 864), ("Mode  8: 1280x1024", 1280, 1024),
        ("Mode  9: 1600x1200", 1600, 1200), ("Mode 10: 2048x1536", 2048, 1536),
        ("Mode 11: 856x480 (wide)", 856, 480),
    ]

    /// Adds id's renderer commands to a client (the `ri.Cmd_AddCommand` calls of `R_Register`).
    ///
    /// Each command finds the renderer through the client, so it does nothing once the client's renderer is
    /// another kind. id also removes a `shaderstate` command at shutdown, which 1.32b never adds.
    ///
    /// - Parameter client: The client.
    func addCommands(to client: GameClient) {
        var shell = client
        shell.addCommand("imagelist") { _, client in Self.scene(of: client).map { client.print($0.imageList()) } }
        shell.addCommand("shaderlist") { arguments, client in
            Self.scene(of: client).map { client.print($0.shaderList(sorted: arguments.count > 1)) }
        }
        shell.addCommand("skinlist") { _, client in Self.scene(of: client).map { client.print($0.skinList()) } }
        shell.addCommand("modellist") { _, client in Self.scene(of: client).map { client.print($0.modelList()) } }
        shell.addCommand("modelist") { _, client in
            client.print("\n" + Self.videoModes.map { $0.description + "\n" }.joined() + "\n")
        }
        shell.addCommand("screenshot") { arguments, client in
            Self.scene(of: client)?.screenshot(arguments: Array(arguments.tokens.dropFirst()), format: .targa)
        }
        shell.addCommand("screenshotJPEG") { arguments, client in
            Self.scene(of: client)?.screenshot(arguments: Array(arguments.tokens.dropFirst()), format: .jpeg)
        }
        shell.addCommand("gfxinfo") { _, client in
            guard let scene = Self.scene(of: client) else { return }
            _ = try? client.variables.register("sys_cpustring", defaultValue: "")
            client.print(scene.graphicsInformation(variables: client.variables))
        }
    }

    /// Returns a client's renderer if it is a Metal scene renderer.
    ///
    /// - Parameter client: The client.
    /// - Returns: The renderer, or `nil`.
    static func scene(of client: GameClient) -> MetalSceneRenderer? { client.renderer as? MetalSceneRenderer }

    /// Returns id's list of the registration's textures (`R_ImageList_f`): each one's uploaded size, whether it
    /// has mipmaps, its texture unit, its format and its wrapping, then the totals.
    ///
    /// Lightmaps show unit 1, as id put them there; the port keeps no units, and puts lightmaps in atlas pages.
    ///
    /// - Returns: The text.
    func imageList() -> String {
        var text = "\n      -w-- -h-- -mm- -TMU- -if-- wrap --name-------\n"
        let entries = materials?.textures.entries ?? []
        var texels = 0
        for (index, entry) in entries.enumerated() {
            texels += entry.uploadWidth * entry.uploadHeight
            let unit = entry.name.hasPrefix("*lightmap") ? 1 : 0
            text += "\(index.paddedText(width: 4)): \(entry.uploadWidth.paddedText(width: 4)) "
            text += "\(entry.uploadHeight.paddedText(width: 4))  \(entry.isMipmapped ? "yes" : "no ")   \(unit)   "
            switch entry.format {
            case .rgb: text += "RGB  "
            case .rgba: text += "RGBA "
            case .rgba8: text += "RGBA8"
            case .rgb8: text += "RGB8"
            case .rgba4: text += "RGBA4"
            case .rgb5: text += "RGB5 "
            }
            text += entry.wrap == .repeat ? "rept " : "clmp "
            text += " \(entry.name)\n"
        }
        return text + " ---------\n \(texels) total texels (not including mipmaps)\n \(entries.count) total images\n\n"
    }

    /// Returns id's list of the registration's materials (`R_ShaderList_f`): each one's pass count, lightmap,
    /// folded second texture, whether a script made it, its back-end path and its name.
    ///
    /// - Parameter sorted: Whether to list the materials in drawing order (`shaderlist` with an argument)
    ///   rather than the order they were made in.
    /// - Returns: The text.
    func shaderList(sorted: Bool) -> String {
        var text = "-----------------------\n"
        guard let materials else { return text + "0 total shaders\n------------------\n" }
        let order = sorted ? materials.sortedHandles : (0..<materials.count).map { MaterialHandle(rawValue: $0) }
        for handle in order {
            let material = materials[handle]
            text += "\(material.unfoggedPassCount) "
            if case .index = material.lightmap { text += "L " } else { text += "  " }
            switch material.multitexture {
            case .add: text += "MT(a) "
            case .modulate: text += "MT(m) "
            case nil: text += "      "
            }
            text += material.isExplicit ? "E " : "  "
            switch material.iterator {
            case .generic: text += "gen "
            case .sky: text += "sky "
            case .lightmappedMultitexture: text += "lmmt"
            case .vertexLitTexture: text += "vlt "
            }
            text += material.isDefault ? ": \(material.name) (DEFAULTED)\n" : ": \(material.name)\n"
        }
        return text + "\(order.count) total shaders\n------------------\n"
    }

    /// Returns id's list of skins (`R_SkinList_f`): each one's number and name, then its surfaces' materials.
    ///
    /// - Returns: The text.
    func skinList() -> String {
        var text = "------------------\n"
        for (index, skin) in models.skins.listing.enumerated() {
            text += "\(index.paddedText(width: 3)):\(skin.name)\n"
            for surface in skin.surfaces {
                let material = materials.map { $0[surface.material].name } ?? ""
                text += "       \(surface.name) = \(material)\n"
            }
        }
        return text + "------------------\n"
    }

    /// Returns id's list of models (`R_Modellist_f`): each one's size, number of distinct levels and name, then
    /// the total.
    ///
    /// Brush models and models that failed to load have no size and one level, as in id.
    ///
    /// - Returns: The text.
    func modelList() -> String {
        var text = ""
        var total = 0
        for (name, kind) in models.models.dropFirst() {
            var (size, levels) = (0, 1)
            if case .mesh(let index) = kind {
                size = models.meshes[index].dataSize
                levels = models.meshes[index].distinctLevelCount
            }
            text += "\(size.paddedText(width: 8)) : (\(levels)) \(name)\n"
            total += size
        }
        return text + "\(total.paddedText(width: 8)) : Total models\n"
    }

    /// Returns id's report on the display and the renderer's choices (`GfxInfo_f`), with Metal's answers in
    /// place of OpenGL's.
    ///
    /// The port has no OpenGL extensions, so that line is empty; it draws indexed triangles in one call, folds
    /// two stages with an added second texture and has no compressed textures, which id's report says as
    /// "single glDrawElements", the texture-environment add and its compression line.
    ///
    /// - Parameter variables: The console's variables, for `r_mode`, `r_fullscreen`, `sys_cpustring`,
    ///   `r_primitives`, `r_textureMode`, `r_picmip`, `r_texturebits`, `r_vertexLight` and `r_finish`.
    /// - Returns: The text.
    func graphicsInformation(variables: ConsoleVariables) -> String {
        let configuration = configuration(size: renderer.targets.size)
        let isFullscreen = variables.integer("r_fullscreen") == 1
        var text = "\nGL_VENDOR: \(configuration.vendorName)\nGL_RENDERER: \(configuration.rendererName)\n"
        text += "GL_VERSION: \(configuration.versionName)\nGL_EXTENSIONS: \n"
        text += "GL_MAX_TEXTURE_SIZE: \(configuration.maximumTextureSize)\n"
        text += "GL_MAX_ACTIVE_TEXTURES_ARB: \(configuration.maximumActiveTextures)\n"
        text += "\nPIXELFORMAT: color(\(configuration.colourBits)-bits) Z(\(configuration.depthBits)-bit) "
        text += "stencil(\(configuration.stencilBits)-bits)\n"
        text += "MODE: \(variables.integer("r_mode")), \(configuration.width) x \(configuration.height) "
        text += "\(isFullscreen ? "fullscreen" : "windowed") hz:\(configuration.displayFrequency)\n"
        let bits = materials?.textures.mappings.overbrightBits ?? 0
        text += "GAMMA: \(configuration.supportsGamma != 0 ? "hardware" : "software") w/ \(bits) overbright bits\n"
        text += "CPU: \(variables.string("sys_cpustring"))\nrendering primitives: "
        switch variables.integer("r_primitives") {
        case -1: text += "none\n"
        case 0, 2: text += "single glDrawElements\n"
        case 1: text += "multiple glArrayElement\n"
        case 3: text += "multiple glColor4ubv + glTexCoord2fv + glVertex3fv\n"
        default: break
        }
        text += "texturemode: \(variables.string("r_textureMode"))\npicmip: \(variables.integer("r_picmip"))\n"
        text += "texture bits: \(variables.integer("r_texturebits"))\nmultitexture: enabled\n"
        text += "compiled vertex arrays: enabled\ntexenv add: enabled\ncompressed textures: disabled\n"
        if variables.integer("r_vertexLight") != 0 { text += "HACK: using vertex lightmap approximation\n" }
        if isPipelined { text += "Using dual processor acceleration\n" }
        if variables.integer("r_finish") != 0 { text += "Forcing glFinish\n" }
        return text
    }
}
