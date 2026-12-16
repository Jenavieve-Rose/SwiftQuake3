// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` (`CIN_DrawCinematic`,
// `CIN_UploadCinematic`) and `code/renderer/tr_shader.c` and `tr_shade.c` (how a video stage plays its film).
import Quake3Assets
import Quake3Commands
public import Quake3Foundation

extension GameClient {
    /// Draws a film's frame where its extents put it (`CIN_DrawCinematic`).
    ///
    /// The frame goes to the renderer at the film's own size. A frame whose size differs from the size it is drawn
    /// at, which only a slot reused before its new film's size is known can have, is first shrunk to 256 × 256 as
    /// id's code does for small textures.
    ///
    /// ```swift
    /// client.drawCinematic(handle)
    /// ```
    ///
    /// - Parameter handle: The film.
    public func drawCinematic(_ handle: Int32) {
        guard CinematicTable.isValid(handle), cinematics.slots[Int(handle)].film.status != .endOfFile else { return }
        let slot = cinematics.slots[Int(handle)]
        guard slot.film.frameOffset != nil else { return }
        let area = scaledFrom640(SIMD4<Float>(slot.area))
        let rectangle = SIMD4<Int32>(
            Int32(truncatingLikeX86: Double(area.x)), Int32(truncatingLikeX86: Double(area.y)),
            Int32(truncatingLikeX86: Double(area.z)), Int32(truncatingLikeX86: Double(area.w)))
        let film = slot.film
        if film.isDirty, film.frameWidth != film.drawSize.width || film.frameHeight != film.drawSize.height {
            renderer.drawStretchRaw(
                rectangle: rectangle, columns: 256, rows: 256, pixels: shrunkFrame(of: film), client: handle,
                isDirty: true)
        } else {
            let pixels = film.frame(in: cinematics.workspace, width: film.drawSize.width, height: film.drawSize.height)
            renderer.drawStretchRaw(
                rectangle: rectangle, columns: Int32(film.drawSize.width), rows: Int32(film.drawSize.height),
                pixels: pixels ?? [], client: handle, isDirty: film.isDirty)
        }
        cinematics.slots[Int(handle)].film.isDirty = false
    }

    /// Hands a film's frame to the renderer for the surfaces that show it (`CIN_UploadCinematic`).
    ///
    /// - Parameter handle: The film.
    public func uploadCinematic(_ handle: Int32) {
        guard let picture = takeCinematicUpload(handle) else { return }
        renderer.uploadCinematic(
            size: SIMD2(256, 256), columns: Int32(picture.columns), rows: Int32(picture.rows), pixels: picture.pixels,
            client: handle, isDirty: picture.isDirty)
    }

    /// Starts a material's video stage's film: looping, silent and clocked for a surface (`videoMap` in
    /// `ParseStage`, `tr_shader.c`).
    ///
    /// The host gives this to the renderer as its way to start the films of video stages.
    ///
    /// ```swift
    /// renderer.startCinematic = { name in try? client.startShaderCinematic(name) }
    /// ```
    ///
    /// - Parameter name: The film's name, as the stage gives it.
    /// - Returns: The film's handle, or `nil` when it can't play.
    /// - Throws: `EngineError.drop(_:)` when all sixteen slots are in use.
    public func startShaderCinematic(_ name: String) throws(EngineError) -> Int? {
        let handle = try playCinematic(name, area: SIMD4(0, 0, 256, 256), flags: [.loop, .silent, .shader])
        return handle >= 0 ? Int(handle) : nil
    }

    /// Runs a video stage's film and returns the frame to upload (`CIN_RunCinematic` and `CIN_UploadCinematic` in
    /// `R_BindAnimatedImage`, `tr_shade.c`).
    ///
    /// The host gives this to the renderer as its way to run the films of video stages.
    ///
    /// ```swift
    /// renderer.runCinematic = { handle in try? client.runShaderCinematic(handle) }
    /// ```
    ///
    /// - Parameter handle: The film.
    /// - Returns: The frame, or `nil` before the film's first.
    /// - Throws: `EngineError` when a console film's end can't clear the variable `nextmap`.
    public func runShaderCinematic(_ handle: Int) throws(EngineError) -> CinematicPicture? {
        try runCinematic(Int32(truncatingIfNeeded: handle))
        return takeCinematicUpload(Int32(truncatingIfNeeded: handle))
    }

    /// Returns the frame `CIN_UploadCinematic` would upload, and steps the film's surface state as it does.
    ///
    /// A film whose surface state is 0 or less stops being marked changed after two uploads, so the surface keeps
    /// its last frame; with `r_inGameVideo` 0, a film stops after its first.
    ///
    /// - Parameter handle: The film.
    /// - Returns: The first 256 × 256 pixels of the film's frame memory, or `nil` before its first frame.
    func takeCinematicUpload(_ handle: Int32) -> CinematicPicture? {
        guard CinematicTable.isValid(handle) else { return nil }
        let index = Int(handle)
        guard let pixels = cinematics.slots[index].film.frame(in: cinematics.workspace, width: 256, height: 256) else {
            return nil
        }
        if cinematics.slots[index].wallState <= 0, cinematics.slots[index].film.isDirty {
            switch cinematics.slots[index].wallState {
            case 0: cinematics.slots[index].wallState = -1
            case -1: cinematics.slots[index].wallState = -2
            default: cinematics.slots[index].film.isDirty = false
            }
        }
        let picture = CinematicPicture(
            columns: 256, rows: 256, pixels: pixels, client: index, isDirty: cinematics.slots[index].film.isDirty)
        if variables.integer("r_inGameVideo") == 0, cinematics.slots[index].wallState == 1 {
            cinematics.slots[index].wallState -= 1
        }
        return picture
    }

    /// Returns a frame shrunk to 256 × 256, as `CIN_DrawCinematic` shrinks one for a card with small textures.
    ///
    /// A frame twice 256 in both directions averages each 2 × 2 block, one twice as wide each pair; any other size
    /// takes every *n*th pixel, reading rows 512 pixels apart for a frame 512 wide and 256 otherwise.
    ///
    /// - Parameter film: The film.
    /// - Returns: The 256 × 256 frame, four bytes a pixel.
    private func shrunkFrame(of film: RoQDecoder) -> [UInt8] {
        let workspace = cinematics.workspace
        let base = (film.frameOffset ?? 0) * 4
        let xStep = film.frameWidth / 256
        let yStep = film.frameHeight / 256
        let rowShift = film.frameWidth == 512 ? 9 : 8
        var pixels = [UInt8](repeating: 0, count: 256 * 256 * 4)
        var output = 0
        func byte(_ offset: Int) -> Int { Int(workspace.pixelByte(base + offset)) }
        if (xStep == 2 && yStep == 2) || (xStep == 2 && yStep == 1) {
            for row in 0..<256 {
                let start = row << (yStep == 2 ? 12 : 11)
                for column in stride(from: 0, to: 2048, by: 8) {
                    for channel in column..<column + 4 {
                        let pair = byte(start + channel) + byte(start + 4 + channel)
                        let sum =
                            yStep == 2 ? pair + byte(start + 2048 + channel) + byte(start + 2048 + 4 + channel) : pair
                        pixels[output] = UInt8(truncatingIfNeeded: sum >> yStep)
                        output += 1
                    }
                }
            }
            return pixels
        }
        for row in 0..<256 {
            for column in 0..<256 {
                let source = (((row * yStep) << rowShift) + column * xStep) * 4
                for channel in 0..<4 { pixels[((row << 8) + column) * 4 + channel] = UInt8(byte(source + channel)) }
            }
        }
        return pixels
    }
}
