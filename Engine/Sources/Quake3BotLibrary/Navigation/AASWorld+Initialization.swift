// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_InitReachability`), botlib/be_aas_main.c (`AAS_ContinueInit`, the
// routing parts of `AAS_LoadMap` and `AAS_StartFrame`, `AAS_SetInitialized`)

import Quake3FileSystem
import Quake3Foundation

extension AASWorld {
    /// Readies a newly loaded map's reachabilities: the file's are kept, or the work of making them again starts
    /// (`AAS_InitReachability`).
    ///
    /// A file with reachabilities keeps them unless `forcereachability` is set. Otherwise every area's list is
    /// emptied, the file will be written once the map is ready, the areas a bot may weapon jump to are marked
    /// (``markWeaponJumpAreas(engine:)``), and the next frames make the reachabilities from area 1 on
    /// (``continueReachability(engine:)``).
    ///
    /// ```swift
    /// world.initializeReachability(files: files, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - files: The game's files, which a made file is written to.
    ///   - engine: Where messages are printed, and what the item positions are traced in.
    mutating func initializeReachability(files: GameFileSystem, engine: some BotLibraryImport) {
        construction = AASConstruction()
        construction.files = files
        guard isLoaded else { return }
        if !file.reachabilities.isEmpty, !routingVariables.forceReachability {
            routing.reachabilityAreaCount = Int32(file.areas.count) + 2
            return
        }
        construction.makesGrappleReachabilities = routingVariables.grappleReachability
        construction.savesFile = true
        routing.reachabilityAreaCount = 1
        construction.lists = Array(repeating: [], count: file.areas.count)
        markWeaponJumpAreas(engine: engine)
    }

    /// Carries on readying a loaded map, and once it is ready marks it so (`AAS_ContinueInit`).
    ///
    /// While reachabilities are being made, each frame makes some (``continueReachability(engine:)``). After the
    /// frame that stores them, the clusters are made when needed (``initializeClustering(engine:)``), the file is
    /// written when anything was made again or `forcewrite` is set (optimised first with `aasoptimize`), the
    /// routing is made (``initializeRouting(engine:)``), and the map is marked ready with a message
    /// (`AAS_SetInitialized`).
    ///
    /// - Parameter engine: Where messages are printed, and what the reachabilities' paths are traced through.
    mutating func continueInitialization(engine: some BotLibraryImport) {
        guard isLoaded, !isInitialized else { return }
        if continueReachability(engine: engine) { return }
        initializeClustering(engine: engine)
        if construction.savesFile || routingVariables.forceWrite {
            if routingVariables.optimize { optimize(engine: engine) }
            if writeFile(fileName, engine: engine) {
                engine.print(.message, "\(fileName) written succesfully\n")
            } else {
                engine.print(.error, "couldn't write \(fileName)\n")
            }
        }
        initializeRouting(engine: engine)
        isInitialized = true
        engine.print(.message, "AAS initialized.\n")
    }

    /// Starts a frame and carries on readying the map, which on the first frame after a map loads makes its routing
    /// (`AAS_StartFrame`).
    ///
    /// It is ``startFrame(time:)``, then ``continueInitialization(engine:)``, then the count of caches filled this
    /// frame starts again. id's library also wrote the routing caches to `maps/<name>.rcd` when `saveroutingcache`
    /// was set; the port doesn't (see `Reference/DIFFERENCES.md`).
    ///
    /// ```swift
    /// world.startFrame(time: levelTime, engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - time: The level's time in seconds.
    ///   - engine: Where messages are printed, and what the routing traces through.
    /// - Returns: ``BotLibraryStatus/noError``.
    @discardableResult
    public mutating func startFrame(time: Float, engine: some BotLibraryImport) -> BotLibraryStatus {
        let status = startFrame(time: time)
        continueInitialization(engine: engine)
        routing.statistics.frameUpdates = 0
        return status
    }
}
