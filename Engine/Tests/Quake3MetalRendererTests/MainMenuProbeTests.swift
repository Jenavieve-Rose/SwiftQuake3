// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Client
@testable import Quake3MetalRenderer

/// T9.6: the retail main menu, drawn by `ui.qvm` through the Metal renderer, against the comparison reference's
/// screenshot of it.
///
/// The screenshot is retail art, so it is never committed: `Scripts/parity.sh` writes it to `Reference/captures`
/// with the time the reference drew it at (`Reference/screen.py`), and the test is skipped until it is there. The
/// banner across the top (`banner5.md3`, drawn by `trap_R_RenderScene`) is a model, which chunks 10.6 and 11.1
/// draw, so its rectangle is left out (owner's call, 15 Dec 2026; the ledger re-runs the test on the whole screen at
/// Phase 11's gate). The tolerance is the design doc's 7.2: a mean absolute error of at most 2/255, and at least
/// 99% of pixels within 8/255 in every channel.
@Suite(
    "T9.6: the retail main menu", .tags(.gpu, .retailData),
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"),
    .enabled(if: MainMenuCapture.load() != nil, "Needs Reference/captures/main-menu.tga: run Scripts/parity.sh"))
struct MainMenuProbeTests {
    @Test("The menu matches the reference within the 7.2 tolerance, the banner's rectangle left out")
    func matchesReference() throws {
        let capture = try #require(MainMenuCapture.load())
        let probe = try MainMenuProbe(width: capture.width, height: capture.height)
        let drawn = try probe.draw(atRealTime: capture.realTime)
        try MainMenuCapture.save(drawn, width: capture.width, height: capture.height)
        let comparison = ScreenComparison(
            drawn: drawn, reference: capture.pixels, width: capture.width,
            excludedRows: 0..<MainMenuCapture.bannerHeight * capture.height / 480)
        #expect(comparison.meanAbsoluteError <= 2.0 / 255, "\(comparison)")
        #expect(comparison.fractionWithinTolerance >= 0.99, "\(comparison)")
    }
}

/// The reference screenshot of the main menu, as `Reference/screen.py` captured it, and where to put the port's.
struct MainMenuCapture {
    /// The height of the banner's view in the menu's 640 × 480 (`Main_MenuDraw`, `ui_menu.c`), the rows left out.
    static let bannerHeight = 120

    /// The folder the reference's captures are in, `Reference/captures`, which git ignores.
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(
        path: "../../../Reference/captures"
    ).standardizedFileURL

    /// The width of the screen in pixels.
    let width: Int

    /// The height of the screen in pixels.
    let height: Int

    /// The user interface's time when the reference drew the frame (`cls.realtime`), in milliseconds.
    let realTime: Int32

    /// The reference's pixels as red, green, blue and alpha bytes, rows top first.
    let pixels: [UInt8]

    /// Returns the capture, or `nil` when there is none or it can't be read.
    ///
    /// - Returns: The capture.
    static func load() -> MainMenuCapture? {
        guard let text = try? String(contentsOf: folder.appending(path: "main-menu.txt"), encoding: .utf8),
            let file = try? Data(contentsOf: folder.appending(path: "main-menu.tga")),
            let image = try? TargaImage(contents: [UInt8](file), file: "main-menu.tga").image
        else { return nil }
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            if parts.count == 2 { fields[String(parts[0])] = String(parts[1]) }
        }
        guard let realTime = fields["realtime"].flatMap({ Int32($0) }), fields["width"] == "\(image.width)",
            fields["height"] == "\(image.height)"
        else { return nil }
        return MainMenuCapture(width: image.width, height: image.height, realTime: realTime, pixels: image.pixels)
    }

    /// Writes a port's frame beside the reference, to look at when a probe fails.
    ///
    /// - Parameters:
    ///   - pixels: The frame as red, green, blue and alpha bytes, rows top first.
    ///   - width: Its width in pixels.
    ///   - height: Its height in pixels.
    ///   - name: The file's name in `Reference/captures`.
    /// - Throws: `EngineError` or a file error when it can't be written.
    static func save(_ pixels: [UInt8], width: Int, height: Int, as name: String = "main-menu-port.tga") throws {
        let shot = Screenshot(
            request: ScreenshotRequest(path: name, format: .targa), width: width, height: height, pixels: pixels)
        let file = try shot.file(gammaTable: Array(0...255), overbrightBits: 0)
        try Data(file).write(to: folder.appending(path: name))
    }
}

/// How far one screen is from another: the measures of the design doc's tolerance (7.2).
struct ScreenComparison: CustomStringConvertible {
    /// The mean of every compared channel's absolute difference, from 0 to 1.
    let meanAbsoluteError: Double

    /// The fraction of compared pixels whose red, green and blue are each within 8/255 of the reference's.
    let fractionWithinTolerance: Double

    /// How many pixels were compared.
    let comparedPixels: Int

    /// Compares red, green and blue of two screens, leaving out some rows; alpha isn't compared.
    ///
    /// - Parameters:
    ///   - drawn: The port's pixels, four bytes each, rows top first.
    ///   - reference: The reference's, the same size.
    ///   - width: The screen's width in pixels.
    ///   - excludedRows: The rows, counted from the top, not compared.
    init(drawn: [UInt8], reference: [UInt8], width: Int, excludedRows: Range<Int>) {
        var total = 0
        var within = 0
        var compared = 0
        for pixel in 0..<min(drawn.count, reference.count) / 4 where !excludedRows.contains(pixel / width) {
            var largest = 0
            for channel in 0..<3 {
                let difference = abs(Int(drawn[pixel * 4 + channel]) - Int(reference[pixel * 4 + channel]))
                total += difference
                largest = max(largest, difference)
            }
            if largest <= 8 { within += 1 }
            compared += 1
        }
        comparedPixels = compared
        meanAbsoluteError = compared == 0 ? 1 : Double(total) / Double(compared * 3) / 255
        fractionWithinTolerance = compared == 0 ? 0 : Double(within) / Double(compared)
    }

    var description: String {
        "MAE \(meanAbsoluteError * 255)/255, \(fractionWithinTolerance * 100)% within 8/255 of \(comparedPixels) pixels"
    }
}

/// A client on the retail data whose user interface draws through a ``MetalSceneRenderer`` into an offscreen
/// surface: the port's half of T9.6.
///
/// The settings match `Reference/screen.py`'s: no overbright bits and no display gamma, id's default texture filter,
/// and the menu's own 640 × 480.
struct MainMenuProbe {
    /// The folder of links to the retail archives, removed when the probe goes.
    let workspace: TemporaryWorkspace

    /// The surface drawn into.
    let surface: OffscreenSurface

    /// The renderer.
    let scene: MetalSceneRenderer

    /// The client, which runs `ui.qvm`.
    let client: GameClient

    /// Makes the surface, the renderer and the client, and starts the client.
    ///
    /// `ui_cdkeychecked` is set first, as `+set ui_cdkeychecked 1` sets it in id's 1.32b, so the menu doesn't ask
    /// for the CD key; the comparison reference resets the read-only variable, so `Reference/screen.py` gives it the
    /// owner's key instead.
    ///
    /// - Parameters:
    ///   - width: The screen's width in pixels.
    ///   - height: Its height.
    /// - Throws: `EngineError` when the renderer or the client can't start.
    init(width: Int, height: Int) throws {
        workspace = try TemporaryWorkspace()
        let files = try GameFileSystem(folders: try workspace.linkRetailArchives())
        let device = try #require(GPUSupport.device)
        surface = try OffscreenSurface(device: device, size: PixelSize(width: width, height: height))
        scene = try MetalSceneRenderer(
            renderer: try MetalRenderer(device: device, surface: surface), assets: GameAssets(files: files),
            milliseconds: { 0 })
        scene.textureSettings.overBrightBits = 0
        scene.textureSettings.deviceSupportsGamma = false
        var variables = ConsoleVariables()
        for (name, value, flags) in Self.hostVariables {
            try variables.register(name, defaultValue: value, flags: flags)
        }
        try variables.set("ui_cdkeychecked", to: "1", by: .player)
        client = GameClient(
            files: files, renderer: scene, sound: RecordingSoundSystem(files: files, recording: CallRecording()),
            variables: variables)
        client.shell.registerVariableCommands()
        client.shell.registerCommands()
        client.shell.registerKeyCommands()
        client.shell.registerFileCommands()
        try client.start()
        if let error = scene.takeError() { throw error }
    }

    /// The variables the host registers before the client starts (`Com_Init`, `common.c`).
    static let hostVariables: [(String, String, ConsoleVariableFlags)] = [
        ("dedicated", "0", .latched), ("com_maxfps", "85", .archive), ("timescale", "1", [.cheat, .systemInfo]),
        ("fixedtime", "0", .cheat), ("com_speeds", "0", []), ("timedemo", "0", .cheat),
        ("com_cameraMode", "0", .cheat), ("sv_running", "0", .readOnly), ("cl_running", "0", .readOnly),
        ("vm_cgame", "1", .archive), ("vm_ui", "1", .archive), ("developer", "0", .temporary),
        ("cl_paused", "0", .readOnly), ("sv_paused", "0", .readOnly),
    ]

    /// Runs frames of 16 milliseconds, the last one shorter, until the client's time is `realTime`, and returns
    /// the last frame.
    ///
    /// - Parameter realTime: The time of the frame to return, in milliseconds since the client started.
    /// - Returns: The frame as red, green, blue and alpha bytes, rows top first.
    /// - Throws: `EngineError` when the client or the renderer stops.
    func draw(atRealTime realTime: Int32) throws -> [UInt8] {
        while client.realTime < realTime {
            try client.shell.executeCommandBuffer()
            try client.runFrame(milliseconds: min(16, realTime - client.realTime))
            if let error = scene.takeError() { throw error }
        }
        try scene.renderer.waitUntilIdle()
        let bytes = surface.readPixels()
        var pixels = bytes
        for index in stride(from: 0, to: bytes.count, by: 4) {
            pixels[index] = bytes[index + 2]
            pixels[index + 2] = bytes[index]
        }
        return pixels
    }
}
