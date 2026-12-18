// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/renderer/tr_init.c` (`R_Register`, `AssertCvarRange`),
// with the variables' readers from `tr_cmds.c` (`RE_BeginFrame`) and `tr_image.c` (`R_SetColorMappings`).
public import Quake3Client
import Quake3Commands
import Quake3Foundation

extension MetalSceneRenderer {
    /// The renderer's console variables, in the order `R_Register` makes them, with id's defaults and flags.
    ///
    /// The values are those of id's code built for Linux, as the client's are (`GameClient.startVariables`),
    /// except `r_smp`: id's Mac build turns it on for a machine with more than one processor (`tr_init.c`'s
    /// `MACOS_X && SMP` branch), which every Mac this port runs on is, so the pipelined back end is the default.
    /// id's Mac build also differs in `r_ext_texture_env_add` (1) and `r_stencilbits` (8), which change nothing
    /// here.
    ///
    /// Five are not id's: `r_ext_texture_filter_anisotropic`, `r_ext_max_anisotropy` and `r_ext_multisample`, with
    /// ioquake3's names and defaults (all off), turn on anisotropic filtering and multisampling, which 1.32b lacked,
    /// and `r_fog` (0, id's fog) chooses per-pixel or volumetric fog, `r_fogShadowLights` how many dynamic
    /// lights cast shafts through it (doc D-21).
    /// The app's host starts them, and `r_picmip` and `r_textureMode`, at the best quality (owner's call).
    ///
    /// Many set up OpenGL (`r_glDriver`, the `r_ext_*` switches, `r_colorbits`, `r_depthbits`, `r_stencilbits`,
    /// `r_stereo`, `r_swapInterval`, `r_primitives`, `r_drawBuffer`, `r_finish`, …) or debug id's back end
    /// (`r_showImages`, `r_measureOverdraw`, `r_logFile`, `r_nobind`, …), which Metal replaces. They are made so
    /// scripts and menus that set them still work, and are otherwise unused; `Reference/DIFFERENCES.md` lists
    /// them. ``readRegistrationVariables()`` and ``readFrameVariables()`` say which settings the rest feed.
    static let rendererVariables: [(name: String, value: String, flags: ConsoleVariableFlags)] = {
        let latchedArchive: ConsoleVariableFlags = [.archive, .latched]
        let restart: [(String, String, ConsoleVariableFlags)] = [
            ("r_glDriver", "libGL.so.1", latchedArchive), ("r_allowExtensions", "1", latchedArchive),
            ("r_ext_compressed_textures", "0", latchedArchive), ("r_ext_gamma_control", "1", latchedArchive),
            ("r_ext_multitexture", "1", latchedArchive), ("r_ext_compiled_vertex_array", "1", latchedArchive),
            ("r_ext_texture_env_add", "0", latchedArchive),
            ("r_ext_texture_filter_anisotropic", "0", latchedArchive), ("r_ext_max_anisotropy", "2", latchedArchive),
            ("r_ext_multisample", "0", latchedArchive), ("r_picmip", "1", latchedArchive),
            ("r_roundImagesDown", "1", latchedArchive), ("r_colorMipLevels", "0", .latched),
            ("r_detailtextures", "1", latchedArchive), ("r_texturebits", "0", latchedArchive),
            ("r_colorbits", "0", latchedArchive), ("r_stereo", "0", latchedArchive),
            ("r_stencilbits", "0", latchedArchive), ("r_depthbits", "0", latchedArchive),
            ("r_overBrightBits", "1", latchedArchive), ("r_ignorehwgamma", "0", latchedArchive),
            ("r_mode", "3", latchedArchive), ("r_fullscreen", "1", latchedArchive),
            ("r_customwidth", "1600", latchedArchive), ("r_customheight", "1024", latchedArchive),
            ("r_customaspect", "1", latchedArchive), ("r_simpleMipMaps", "1", latchedArchive),
            ("r_vertexLight", "0", latchedArchive), ("r_uifullscreen", "0", []),
            ("r_subdivisions", "4", latchedArchive), ("r_smp", "1", latchedArchive),
            ("r_ignoreFastPath", "1", latchedArchive), ("r_displayRefresh", "0", .latched),
            ("r_fullbright", "0", [.latched, .cheat]), ("r_mapOverBrightBits", "2", .latched),
            ("r_intensity", "1", .latched), ("r_singleShader", "0", [.cheat, .latched]),
            ("r_fog", "0", latchedArchive),
            ("r_fogShadowLights", "4", latchedArchive), ("r_fogHaze", "0", latchedArchive),
        ]
        let anyTime: [(String, String, ConsoleVariableFlags)] = [
            ("r_lodCurveError", "250", [.archive, .cheat]), ("r_lodbias", "0", .archive),
            ("r_flares", "0", .archive), ("r_znear", "4", .cheat), ("r_ignoreGLErrors", "1", .archive),
            ("r_fastsky", "0", .archive), ("r_inGameVideo", "1", .archive), ("r_drawSun", "0", .archive),
            ("r_dynamiclight", "1", .archive), ("r_lateLatch", "0", .archive), ("r_dlightBacks", "1", .archive),
            ("r_finish", "0", .archive),
            ("r_textureMode", "GL_LINEAR_MIPMAP_NEAREST", .archive), ("r_swapInterval", "0", .archive),
            ("r_gamma", "1", .archive), ("r_facePlaneCull", "1", .archive), ("r_railWidth", "16", .archive),
            ("r_railCoreWidth", "6", .archive), ("r_railSegmentLength", "32", .archive),
            ("r_primitives", "0", .archive), ("r_ambientScale", "0.6", .cheat), ("r_directedScale", "1", .cheat),
            ("r_showImages", "0", .temporary), ("r_debuglight", "0", .temporary), ("r_debugSort", "0", .cheat),
            ("r_printShaders", "0", []), ("r_saveFontData", "0", []), ("r_nocurves", "0", .cheat),
            ("r_drawworld", "1", .cheat), ("r_lightmap", "0", []), ("r_portalOnly", "0", .cheat),
            ("r_flareSize", "40", .cheat), ("r_flareFade", "7", .cheat), ("r_showSmp", "0", .cheat),
            ("r_skipBackEnd", "0", .cheat), ("r_measureOverdraw", "0", .cheat), ("r_lodscale", "5", .cheat),
            ("r_norefresh", "0", .cheat), ("r_drawentities", "1", .cheat), ("r_ignore", "1", .cheat),
            ("r_nocull", "0", .cheat), ("r_novis", "0", .cheat), ("r_showcluster", "0", .cheat),
            ("r_speeds", "0", .cheat), ("r_verbose", "0", .cheat), ("r_logFile", "0", .cheat),
            ("r_debugSurface", "0", .cheat), ("r_nobind", "0", .cheat), ("r_showtris", "0", .cheat),
            ("r_showsky", "0", .cheat), ("r_shownormals", "0", .cheat), ("r_clear", "0", .cheat),
            ("r_offsetfactor", "-1", .cheat), ("r_offsetunits", "-2", .cheat), ("r_drawBuffer", "GL_BACK", .cheat),
            ("r_lockpvs", "0", .cheat), ("r_noportals", "0", .cheat), ("cg_shadows", "1", []),
            ("r_maxpolys", "600", []), ("r_maxpolyverts", "3000", []),
        ]
        return (restart + anyTime).map { (name: $0.0, value: $0.1, flags: $0.2) }
    }()

    /// The variables `R_Register` holds in a range with `AssertCvarRange`, each to whole numbers, as id asks.
    ///
    /// id asks for a whole `r_znear` too, but its test compares `(int)value` with `atoi`'s reading of the text,
    /// which differ only for text such as `1e3`: a fraction passes.
    static let checkedRanges: [String: ClosedRange<Float>] = [
        "r_picmip": 0...16, "r_displayRefresh": 0...200, "r_znear": 0.001...200,
    ]

    /// Makes the renderer's console variables and adds its commands to a client (`R_Register`).
    ///
    /// Afterwards each ``beginRegistration()`` applies what the console latched and reads the variables that
    /// only a restart changes, and each ``beginFrame(stereoFrame:)`` reads the rest. The client keeps the
    /// renderer, which keeps only a weak reference back; materials' video stages play the client's films
    /// (``connectFilms(to:)``). The commands are id's: `imagelist`, `shaderlist`,
    /// `skinlist`, `modellist`, `modelist`, `screenshot`, `screenshotJPEG` and `gfxinfo`.
    ///
    /// ```swift
    /// let client = GameClient(files: files, renderer: scene, sound: sound)
    /// try scene.attach(to: client)
    /// try client.start()
    /// ```
    ///
    /// - Parameter client: The client whose console holds the variables and commands.
    /// - Throws: `EngineError.fatal` when the console has no room for another variable.
    public func attach(to client: GameClient) throws(EngineError) {
        for variable in Self.rendererVariables {
            try client.variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
        }
        self.client = client
        appliedTextureMode = nil
        addCommands(to: client)
        connectFilms(to: client)
    }

    /// Applies what the console latched and reads the variables a restart changes (`R_Register` as `R_Init`
    /// calls it from `RE_BeginRegistration`).
    ///
    /// Making each variable again gives a latched one its waiting value, as `Cvar_Get` does, and the ranges id
    /// checks are held. Then the latched variables set the textures, the materials, the world's loading, the back
    /// end, the anisotropy and the samples a pixel has, and the per-frame ones are read too, so the colour mappings the registration makes use the
    /// current gamma. A too-low `r_intensity` is written back as 1, as `R_SetColorMappings` does.
    func readRegistrationVariables() {
        guard let client else { return }
        do {
            for variable in Self.rendererVariables {
                try client.variables.register(variable.name, defaultValue: variable.value, flags: variable.flags)
                if let range = Self.checkedRanges[variable.name] {
                    try holdInRange(variable.name, range, variables: &client.variables)
                }
            }
            let variables = client.variables
            textureSettings.picmip = Int(variables.integer("r_picmip"))
            textureSettings.roundsImagesDown = variables.integer("r_roundImagesDown") != 0
            textureSettings.usesSimpleMipMaps = variables.integer("r_simpleMipMaps") != 0
            textureSettings.colorsMipLevels = variables.integer("r_colorMipLevels") != 0
            textureSettings.textureBits = Int(variables.integer("r_texturebits"))
            textureSettings.overBrightBits = Int(variables.integer("r_overBrightBits"))
            textureSettings.intensity = variables.number("r_intensity")
            textureSettings.isFullscreen = variables.integer("r_fullscreen") != 0
            textureSettings.deviceSupportsGamma = variables.integer("r_ignorehwgamma") == 0
            materialSettings.usesDetailTextures = variables.integer("r_detailtextures") != 0
            materialSettings.usesVertexLighting = variables.integer("r_vertexLight") != 0
            materialSettings.ignoresFastPaths = variables.integer("r_ignoreFastPath") != 0
            worldSettings.subdivisions = variables.number("r_subdivisions")
            worldSettings.mapOverbrightBits = Int(variables.integer("r_mapOverBrightBits"))
            worldSettings.usesVertexLighting = variables.integer("r_vertexLight") != 0
            worldSettings.fog = FogMode(variable: Int(variables.integer("r_fog")))
            worldSettings.fogShadowLights = min(
                max(Int(variables.integer("r_fogShadowLights")), 0), ShadowMaps.maximumLights)
            worldSettings.fogHaze = max(variables.number("r_fogHaze"), 0)
            worldSettings.isFullbright = variables.integer("r_fullbright") != 0
            worldSettings.usesSingleMaterial = variables.integer("r_singleShader") != 0
            isPipelined = variables.integer("r_smp") != 0
            let isAnisotropic = variables.integer("r_ext_texture_filter_anisotropic") != 0
            maximumAnisotropy = isAnisotropic ? min(max(Int(variables.integer("r_ext_max_anisotropy")), 1), 16) : 1
            requestedSampleCount = max(Int(variables.integer("r_ext_multisample")), 1)
            if variables.number("r_intensity") <= 1, variables.string("r_intensity") != "1" {
                try client.variables.set("r_intensity", to: "1")
            }
        } catch {
            pendingError = error
        }
        readFrameVariables()
    }

    /// Reads the variables id's renderer reads as it goes into the settings the next view and frame use
    /// (`RE_BeginFrame`, and the `r_*` reads of `tr_main.c`, `tr_world.c`, `tr_backend.c` and the rest).
    ///
    /// - `r_gamma` is held between 0.5 and 3 and written back, as `R_SetColorMappings` does; a change remakes
    ///   the display's ramp in ``beginFrame(stereoFrame:)``.
    /// - A changed `r_textureMode` changes every mipmapped texture's filter, or prints `bad filter name`
    ///   (`GL_TextureMode`).
    /// - `r_uifullscreen` is read here, so materials made after the frame starts see it; id read it as each
    ///   material was finished.
    /// - `com_parallel` is the engine's, read when the host made it.
    func readFrameVariables() {
        guard let client else { return }
        let gamma = client.variables.number("r_gamma")
        if gamma < 0.5 || gamma > 3 {
            do {
                try client.variables.set("r_gamma", to: gamma < 0.5 ? "0.5" : "3.0")
            } catch {
                pendingError = error
            }
        }
        let variables = client.variables
        textureSettings.gamma = variables.number("r_gamma")
        let mode = variables.string("r_textureMode")
        // Without textures yet, the first frame after the registration applies the mode.
        if mode != appliedTextureMode, materials != nil {
            appliedTextureMode = mode
            if materials?.textures.setTextureMode(named: mode) == true, let applied = TextureMode(named: mode) {
                textureSettings.textureMode = applied
            }
        }
        materialSettings.isUserInterfaceFullScreen = variables.integer("r_uifullscreen") != 0
        materials?.settings.isUserInterfaceFullScreen = materialSettings.isUserInterfaceFullScreen
        readWorldVariables(variables)
    }

    /// Reads the variables that set how views are culled, lit, sorted and drawn into ``worldSettings``.
    ///
    /// - Parameter variables: The console's variables.
    private func readWorldVariables(_ variables: ConsoleVariables) {
        func isOn(_ name: String) -> Bool { variables.integer(name) != 0 }
        worldSettings.lightmapMode = Int(variables.integer("r_lightmap"))
        worldSettings.lodCurveError = variables.number("r_lodCurveError")
        worldSettings.ignoresVisibility = isOn("r_novis")
        worldSettings.ignoresCulling = isOn("r_nocull")
        worldSettings.cullsFacePlanes = isOn("r_facePlaneCull")
        worldSettings.omitsCurves = isOn("r_nocurves")
        worldSettings.locksVisibility = isOn("r_lockpvs")
        worldSettings.drawsWorld = isOn("r_drawworld")
        worldSettings.drawsEntities = isOn("r_drawentities")
        worldSettings.drawsDynamicLights = isOn("r_dynamiclight")
        worldSettings.ambientScale = variables.number("r_ambientScale")
        worldSettings.directedScale = variables.number("r_directedScale")
        worldSettings.nearDistance = variables.number("r_znear")
        worldSettings.usesFastSky = isOn("r_fastsky")
        worldSettings.latchesView = isOn("r_lateLatch")
        worldSettings.showsSky = isOn("r_showsky")
        worldSettings.drawsPortals = !isOn("r_noportals")
        worldSettings.drawsPortalOnly = isOn("r_portalOnly")
        worldSettings.offsetFactor = variables.number("r_offsetfactor")
        worldSettings.offsetUnits = variables.number("r_offsetunits")
        worldSettings.speeds = Int(variables.integer("r_speeds"))
        worldSettings.lodScale = variables.number("r_lodscale")
        worldSettings.lodBias = Int(variables.integer("r_lodbias"))
        worldSettings.shadows = Int(variables.integer("cg_shadows"))
        worldSettings.drawsFlares = isOn("r_flares")
        worldSettings.flareSize = variables.number("r_flareSize")
        worldSettings.flareFade = variables.number("r_flareFade")
        worldSettings.railWidth = variables.integer("r_railWidth")
        worldSettings.railCoreWidth = variables.integer("r_railCoreWidth")
        worldSettings.railSegmentLength = variables.number("r_railSegmentLength")
        worldSettings.showsTriangles = isOn("r_showtris")
        worldSettings.showsNormals = isOn("r_shownormals")
        if let parallel = variables["com_parallel"] { worldSettings.isParallel = parallel.integer != 0 }
    }

    /// Holds a variable to whole numbers in a range, with id's warnings, setting it as the engine
    /// (`AssertCvarRange`).
    ///
    /// - Parameters:
    ///   - name: The variable's name.
    ///   - range: The values allowed.
    ///   - variables: The console's variables.
    /// - Throws: `EngineError.fatal` when a variable can't be set.
    private func holdInRange(_ name: String, _ range: ClosedRange<Float>, variables: inout ConsoleVariables)
        throws(EngineError)
    {
        guard let variable = variables[name] else { return }
        let value = variable.number
        // `(int)cv->value` is undefined in C outside an int's range; the port leaves such a value alone.
        if value.isFinite, value >= -2_147_483_648, value < 2_147_483_648, Int32(value) != variable.integer {
            notices.append(ConsoleNotice("WARNING: cvar '\(name)' must be integral (\(Self.cFixed(value)))\n"))
            try variables.set(name, to: "\(variable.integer)")
        }
        let held = variables.number(name)
        if held < range.lowerBound {
            let text = "(\(Self.cFixed(held)) < \(Self.cFixed(range.lowerBound)))"
            notices.append(ConsoleNotice("WARNING: cvar '\(name)' out of range \(text)\n"))
            try variables.set(name, to: Self.cFixed(range.lowerBound))
        } else if held > range.upperBound {
            let text = "(\(Self.cFixed(held)) > \(Self.cFixed(range.upperBound)))"
            notices.append(ConsoleNotice("WARNING: cvar '\(name)' out of range \(text)\n"))
            try variables.set(name, to: Self.cFixed(range.upperBound))
        }
    }

    /// Returns a number as C's `%f` writes a `float` passed to `printf`: six decimals.
    ///
    /// Numbers of 9 × 10¹² or more, which no range here comes near, are written as Swift writes them.
    ///
    /// ```swift
    /// MetalSceneRenderer.cFixed(0.001)  // "0.001000"
    /// MetalSceneRenderer.cFixed(-2.5)  // "-2.500000"
    /// ```
    ///
    /// - Parameter value: The number.
    /// - Returns: The text.
    static func cFixed(_ value: Float) -> String {
        let magnitude = Double(value.magnitude)
        guard value.isFinite, magnitude < 9e12 else { return "\(value)" }
        let units = Int64((magnitude * 1_000_000).rounded(.toNearestOrEven))
        let fraction = String(units % 1_000_000)
        let sign = value.sign == .minus ? "-" : ""
        return sign + "\(units / 1_000_000)." + String(repeating: "0", count: 6 - fraction.count) + fraction
    }
}
