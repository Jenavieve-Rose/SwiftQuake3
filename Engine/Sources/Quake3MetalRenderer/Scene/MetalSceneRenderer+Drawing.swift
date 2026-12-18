// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Client
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

extension MetalSceneRenderer {
    /// Returns a material's handle for a name, loading its script or image the first time (`RE_RegisterShader`,
    /// `RE_RegisterShaderNoMip`).
    ///
    /// - Parameters:
    ///   - name: The material's name or image path.
    ///   - hasMipmaps: Whether an image without a script is mipmapped and reduced by `r_picmip`.
    /// - Returns: The handle, or 0 when there is nothing by that name or no registration has started.
    public func registerShader(_ name: String, hasMipmaps: Bool) -> Int32 {
        guard var materials else { return 0 }
        do {
            let handle = hasMipmaps ? try materials.register(name) : try materials.registerWithoutMipmaps(name)
            self.materials = materials
            try sendToGPU()
            return Int32(handle.rawValue)
        } catch {
            self.materials = materials
            pendingError = error
            return 0
        }
    }

    /// Returns a font's `fontInfo_t`, registering its glyphs' materials the first time (`RE_RegisterFont`).
    ///
    /// - Parameters:
    ///   - name: The font's name, which only FreeType used.
    ///   - pointSize: The size in points.
    /// - Returns: The structure's bytes, or `nil` when there is no font of that size.
    public func registerFont(named name: String, pointSize: Int32) -> [UInt8]? {
        guard var materials else { return nil }
        defer { self.materials = materials }
        do {
            let bytes = try fonts.register(pointSize: Int(pointSize), files: assets.files, materials: &materials)
            self.materials = materials
            try sendToGPU()
            return bytes
        } catch {
            pendingError = error
            return nil
        }
    }

    /// Makes one material draw as another from a time on (`R_RemapShader`).
    ///
    /// - Parameters:
    ///   - old: The material that changes.
    ///   - new: The material it draws as.
    ///   - offset: The time offset in seconds, as text.
    public func remapShader(_ old: String, to new: String, offset: String) {
        guard var materials else { return }
        do {
            try materials.remap(old, to: new, timeOffset: offset)
            self.materials = materials
            try sendToGPU()
        } catch {
            self.materials = materials
            pendingError = error
        }
    }

    /// Sets the colour of the pictures drawn next, white for `nil` (`RE_SetColor`).
    ///
    /// - Parameter colour: Red, green, blue and alpha, 0 to 1.
    public func setColour(_ colour: SIMD4<Float>?) {
        guard isRegistered else { return }
        commands.add(.setColour(colour ?? SIMD4(repeating: 1)))
    }

    /// Draws part of a material's image stretched over a rectangle of the screen (`RE_StretchPic`).
    ///
    /// - Parameters:
    ///   - x: The rectangle's left, in pixels.
    ///   - y: Its top.
    ///   - width: Its width.
    ///   - height: Its height.
    ///   - textureCoordinates: *s* and *t* of the image's top left, then of its bottom right.
    ///   - shader: The material's handle; one out of range draws the default material.
    public func drawStretchPicture(
        x: Float, y: Float, width: Float, height: Float, textureCoordinates: SIMD4<Float>, shader: Int32
    ) {
        guard isRegistered, var materials else { return }
        let material = materials.material(numbered: Int(shader))
        notices += materials.takeNotices()
        self.materials = materials
        commands.add(
            .stretchPicture(
                StretchPicture(
                    material: material, rectangle: [x, y, width, height], textureCoordinates: textureCoordinates)))
    }

    /// Draws a film's frame over a rectangle of the screen (`RE_StretchRaw`).
    ///
    /// - Parameters:
    ///   - rectangle: The left, top, width and height in pixels.
    ///   - columns: The frame's width in texels, a power of 2.
    ///   - rows: Its height, a power of 2.
    ///   - pixels: Its texels, four bytes each, rows top first.
    ///   - client: The film's number.
    ///   - isDirty: Whether the texels changed since the film's last frame.
    public func drawStretchRaw(
        rectangle: SIMD4<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32, isDirty: Bool
    ) {
        guard isRegistered else { return }
        commands.add(
            .stretchRaw(
                rectangle: rectangle,
                frame: CinematicFrame(
                    columns: Int(columns), rows: Int(rows), pixels: pixels, client: Int(client), isDirty: isDirty)))
    }

    /// Puts a film's frame in its texture without drawing it (`RE_UploadCinematic`).
    ///
    /// - Parameters:
    ///   - size: The size it is drawn at, which id didn't use.
    ///   - columns: The frame's width in texels.
    ///   - rows: Its height.
    ///   - pixels: Its texels, four bytes each, rows top first.
    ///   - client: The film's number.
    ///   - isDirty: Whether the texels changed since the film's last frame.
    public func uploadCinematic(
        size: SIMD2<Int32>, columns: Int32, rows: Int32, pixels: [UInt8], client: Int32, isDirty: Bool
    ) {
        commands.add(
            .uploadCinematic(
                CinematicFrame(
                    columns: Int(columns), rows: Int(rows), pixels: pixels, client: Int(client), isDirty: isDirty)))
    }

    /// Starts a frame (`RE_BeginFrame`, `tr_cmds.c`).
    ///
    /// - Parameter stereoFrame: 0 for both eyes; there is no stereo, so 1 or 2 stops the game, as in id's.
    public func beginFrame(stereoFrame: Int32) {
        guard isRegistered else { return }
        guard stereoFrame == 0 else {
            pendingError = .fatal("RE_BeginFrame: Stereo is disabled, but stereoFrame was \(stereoFrame)")
            return
        }
        readFrameVariables()
        // RE_BeginFrame: a changed r_gamma remakes the colour mappings' ramp.
        if rampGamma != textureSettings.gamma { setDisplayRamp(ColorMappings(settings: textureSettings)) }
        commands.add(.drawBuffer)
    }

    /// Ends the frame: plans its commands, draws them and shows the frame (`RE_EndFrame`, `R_IssueRenderCommands`).
    ///
    /// A screenshot the frame took is written to its file. The frame drains its own autorelease pool, which
    /// catches the encoders and descriptors Metal autoreleases: a game thread, an actor's included, drains none,
    /// and without it every frame would keep them (A10.1).
    ///
    /// With ``isPipelined`` set the frame's plan is made here and its encoding runs on the ``RenderActor`` after
    /// this returns; the next frame's end waits for it first, so at most one frame is in the back end.
    public func endFrame() {
        guard isRegistered else { return }
        autoreleasepool { finishFrame() }
    }

    /// Plans, draws and shows the frame that ``endFrame()`` ends, keeping any error for ``takeError()``.
    private func finishFrame() {
        commands.add(.swapBuffers)
        do {
            try sendToGPU()
            defer {
                // R_ToggleSmpFrame: the next frame's scenes start empty.
                scene.beginFrame()
                frontEnd.beginFrame()
            }
            if let report = speedsReport(imageBytes: lastImageBytes) { notices.append(report) }
            guard var planner, let materials else { return }
            planner.drawSurfaces = frontEnd.drawSurfaces
            planner.polygons = scene.polygons
            planner.world = world
            planner.worldSettings = worldSettings
            planner.latchBasis = worldSettings.latchesView ? viewLatch?.basis() : nil
            planner.screenSize = SIMD2(renderer.targets.size.width, renderer.targets.size.height)
            encoder.polygonOffset = (worldSettings.offsetFactor, worldSettings.offsetUnits)
            encoder.isParallel = worldSettings.isParallel
            if isPipelined && !hasShaderFilms {
                // RB_RenderThread runs the whole command list, planning included, while the game goes on; the
                // planner comes back at the next syncBackEnd().
                let frame = unsafe UnplannedFrame(
                    renderer: renderer, encoder: encoder, cache: cache, registry: materials.textures,
                    files: assets.files, planner: planner, commands: commands.takeCommands(),
                    measuresImages: worldSettings.speeds == 1)
                self.planner = nil
                unsafe backEnd.start(frame)
                isBackEndBusy = true
                return
            }
            planner.flareResults = try renderer.flareResults(count: planner.pendingFlareTests, encoder: encoder)
            let plan = try planner.plan(commands.takeCommands())
            notices += plan.notices
            planner.drawSurfaces = []
            planner.polygons = []
            self.planner = planner
            if worldSettings.speeds == 1 { lastImageBytes = Self.imageBytes(of: plan, registry: materials.textures) }
            let frame = unsafe BackEndFrame(
                renderer: renderer, encoder: encoder, cache: cache, plan: plan, registry: materials.textures,
                files: assets.files)
            if isPipelined {
                // R_IssueRenderCommands with r_smp: the render thread draws while the game goes on.
                unsafe backEnd.start(frame)
                isBackEndBusy = true
            } else {
                try unsafe frame.draw()
            }
        } catch {
            _ = commands.takeCommands()
            pendingError = error
        }
    }
}
