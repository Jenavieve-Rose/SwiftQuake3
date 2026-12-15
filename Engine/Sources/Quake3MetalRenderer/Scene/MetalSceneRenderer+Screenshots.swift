// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Commands
import Quake3FileSystem
import Quake3Foundation

extension MetalSceneRenderer {
    /// Runs the `screenshot` or `screenshotJPEG` command (`R_ScreenShot_f`, `R_ScreenShotJPEG_f`, `tr_init.c`).
    ///
    /// - `levelshot` takes the menu's thumbnail of the map, `levelshots/<map>.tga`.
    /// - `silent` takes a numbered shot without saying so.
    /// - Any other single word names the shot, `screenshots/<word>.tga` or `.jpg`.
    /// - With no word, the first number from the last one used whose file isn't in the saved folder names it,
    ///   `screenshots/shot0000.tga` onwards. Like id's, the TGA scan gives up at 9999 even when that one is free.
    ///
    /// The shot is read back where the command falls in the frame's commands.
    ///
    /// ```swift
    /// scene.screenshot(arguments: ["silent"], format: .targa)
    /// ```
    ///
    /// - Parameters:
    ///   - arguments: The command's words after its name.
    ///   - format: ``ScreenshotFormat/targa`` or ``ScreenshotFormat/jpeg``.
    public func screenshot(arguments: [String], format: ScreenshotFormat) {
        guard isRegistered else { return }
        let first = arguments.first ?? ""
        let suffix = format == .jpeg ? "jpg" : "tga"
        if first == "levelshot" {
            guard let map = worldBaseName else {
                notices.append(ConsoleNotice("levelshot needs a map\n"))
                return
            }
            let path = "levelshots/\(map).tga"
            commands.add(.screenshot(ScreenshotRequest(path: path, format: .levelshot)))
            notices.append(ConsoleNotice("Wrote \(path)\n"))
            return
        }
        let isSilent = first == "silent"
        let path: String
        if arguments.count == 1 && !isSilent {
            path = "screenshots/\(first).\(suffix)"
        } else {
            var number = lastScreenshotNumber[format] ?? 0
            while number <= 9999 && assets.files.savedFileExists(at: Self.screenshotPath(number, suffix: suffix)) {
                number += 1
            }
            let candidate = Self.screenshotPath(number, suffix: suffix)
            // R_ScreenShot_f tests `>= 9999`, R_ScreenShotJPEG_f `== 10000`.
            guard format == .jpeg ? number != 10_000 : number < 9999 else {
                lastScreenshotNumber[format] = number
                notices.append(ConsoleNotice("ScreenShot: Couldn't create a file\n"))
                return
            }
            lastScreenshotNumber[format] = number + 1
            path = candidate
        }
        commands.add(.screenshot(ScreenshotRequest(path: path, format: format)))
        if !isSilent { notices.append(ConsoleNotice("Wrote \(path)\n")) }
    }

    /// Returns the path of a numbered screenshot (`R_ScreenshotFilename`).
    ///
    /// ```swift
    /// MetalSceneRenderer.screenshotPath(42, suffix: "tga")  // "screenshots/shot0042.tga"
    /// ```
    ///
    /// - Parameters:
    ///   - number: The number; one outside 0 to 9999 gives 9999.
    ///   - suffix: `tga` or `jpg`.
    /// - Returns: The path.
    static func screenshotPath(_ number: Int, suffix: String) -> String {
        let clamped = (0...9999).contains(number) ? number : 9999
        let digits = String(clamped)
        return "screenshots/shot\(String(repeating: "0", count: 4 - digits.count))\(digits).\(suffix)"
    }
}
