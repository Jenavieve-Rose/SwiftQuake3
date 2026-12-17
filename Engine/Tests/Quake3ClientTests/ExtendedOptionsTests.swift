// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// T14F.9: with `ui_extendedOptions 1` the native menus show the port's settings and set their variables (D-24).
///
/// Each test plays a ``MenuSession`` through the native user interface alone, since `ui.qvm` has no such pages,
/// and reads the variables and queued commands the replay records after its last step. With the variable unset,
/// T13.8 (``MenuSessionTests``) still compares id's pages with the bytecode's.
///
/// The port's graphics page has its preset at 114 and a row every 18 below it from 150: fullscreen, V-Sync, Max
/// FPS, lighting, geometric detail, texture detail, texture filter, anisotropic filtering, anti-aliasing, fog,
/// fog lights, haze and shadows. Its sound page keeps the effects and music sliders at 213 and 231, then has
/// spatial audio, reverb and occlusion.
@Suite("Port's own option pages (T14F.9)")
struct ExtendedOptionsTests {
    @Test(
        "A preset and accept set the port's graphics variables and restart the renderer", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func presetAndAccept() throws {
        // Unset variables read as a custom set of choices; one click moves the preset on to high quality.
        let steps =
            MenuSession.openSystem + MenuSessionStep.click(420, 118) + [.frame(16)]
            + MenuSessionStep.click(580, 448)
        let state = try Self.play(steps)
        #expect(state.variables["r_fog"] == "2")
        #expect(state.variables["r_ext_multisample"] == "4")
        #expect(state.variables["r_ext_texture_filter_anisotropic"] == "1")
        #expect(state.variables["r_ext_max_anisotropy"] == "16")
        #expect(state.variables["r_fogShadowLights"] == "4")
        #expect(state.variables["r_fogHaze"] == "0")
        #expect(state.variables["cg_shadows"] == "4")
        #expect(state.variables["r_picmip"] == "0")
        #expect(state.variables["r_textureMode"] == "GL_LINEAR_MIPMAP_LINEAR")
        #expect(state.pending.contains("vid_restart"))
    }

    @Test(
        "V-Sync and Max FPS are set at once, without accept", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func switchesAtOnce() throws {
        // The replay's host starts `com_maxfps` at id's 85, the third choice; two clicks move it to 144.
        let steps =
            MenuSession.openSystem + MenuSessionStep.click(420, 172) + [.frame(16)]
            + MenuSessionStep.click(420, 190) + [.frame(16)] + MenuSessionStep.click(420, 190) + [.frame(16)]
        let state = try Self.play(steps)
        #expect(state.variables["r_swapInterval"] == "1")
        #expect(state.variables["com_maxfps"] == "144")
        #expect(!state.pending.contains("vid_restart"))
        #expect(state.variables["r_fog"] == nil)
    }

    @Test(
        "The sound page sets occlusion and spatial audio, restarting the sound", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func soundPage() throws {
        let steps =
            MenuSession.openSystem + MenuSessionStep.click(180, 247) + [.frame(16)]
            + MenuSessionStep.click(420, 289) + [.frame(16)] + MenuSessionStep.click(420, 253)
        let state = try Self.play(steps)
        #expect(state.variables["s_occlusion"] == "1")
        #expect(state.variables["s_spatialMode"] == "classic")
        #expect(state.pending.contains("snd_restart"))
        #expect(state.variables["s_compression"] == nil)
    }

    @Test(
        "The game options leave out Sync Every Frame and move Force Player Models up", .tags(.retailData),
        .enabled(if: RetailData.isAvailable))
    func gameOptions() throws {
        // id's page has Sync Every Frame at 274 and Force Player Models at 292.
        let steps =
            MenuSession.openMain + MenuSessionStep.click(320, 214) + [.frame(16)] + MenuSessionStep.click(320, 248)
            + [.frame(16)] + MenuSessionStep.click(380, 276) + [.frame(16)]
        let state = try Self.play(steps)
        #expect(state.variables["cg_forcemodel"] == "1")
        #expect(state.variables["r_finish"] != "1")
    }

    /// The variables and queued commands a session left.
    struct EndState {
        /// Every variable's value, by name.
        var variables: [String: String] = [:]

        /// The commands still in the buffer, one per line.
        var pending: [String] = []
    }

    /// Plays steps through the native user interface with `ui_extendedOptions 1` and returns what they left.
    ///
    /// - Parameter steps: The steps, played after the variable is set.
    /// - Returns: The variables and the queued commands after the last step.
    /// - Throws: An error when the retail data can't be mounted.
    static func play(_ steps: [MenuSessionStep]) throws -> EndState {
        let workspace = try TemporaryWorkspace()
        let folders = try workspace.linkRetailArchives()
        // The main menu's layout depends on the mods beside the base game, as in T13.8.
        try MenuSessionTests.addMods(to: workspace)
        let replay = try MenuSessionReplay(files: try GameFileSystem(folders: folders), isNative: true)
        let session = MenuSession(
            "extended options", chunk: "14F.13", steps: [.variable("ui_extendedOptions", "1")] + steps)
        var state = EndState()
        for line in replay.play(session) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if fields.first == "variable", fields.count >= 3 { state.variables[fields[1]] = fields[2] }
            if fields.first == "pending", fields.count >= 2 { state.pending.append(fields[1]) }
        }
        return state
    }
}
