// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3BotLibrary
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport

/// The verbs of `Reference/id/bots_reach.c`: making a map's reachabilities, clusters and file again.
extension AASReplay {
    /// Runs a step of `Reference/id/bots_reach.c`; returns `false` when the verb isn't one of its.
    ///
    /// - `reachbuild <step> <frames>` starts frames every `step` seconds until the map is ready or `frames` have
    ///   run, and writes the frames run, whether the map is ready and whether its file is to be saved.
    /// - `reachfile <path>` writes the size and CRC-32 of a file the library wrote, its path starting with the
    ///   capture's `home` folder.
    ///
    /// - Parameter step: The step.
    /// - Returns: Whether the step was one of these verbs.
    mutating func runConstruction(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "reachbuild":
            let interval = step.field(0).floatPrefix
            let limit = step.number(1)
            var frame = 0
            var time: Float = 0
            while frame < limit, world.isLoaded, !world.isInitialized {
                time += interval
                world.startFrame(time: time, engine: engine)
                frame += 1
            }
            let ready = world.isInitialized ? "1" : "0"
            write(["reachbuild", "\(frame) \(ready) \(world.savesFile ? 1 : 0)"])
        case "reachfile":
            let path = step.field(0).split(separator: "/").dropFirst().joined(separator: "/")
            let location = files.folders.saved.appending(path: path)
            guard let bytes = try? Data(contentsOf: location) else {
                write(["reachfile", "missing"])
                return true
            }
            var checksum = CRC32()
            checksum.update(with: Array(bytes))
            write(["reachfile", "\(bytes.count) \(checksum.value.eightHexadecimalDigits)"])
        default:
            return false
        }
        return true
    }
}
