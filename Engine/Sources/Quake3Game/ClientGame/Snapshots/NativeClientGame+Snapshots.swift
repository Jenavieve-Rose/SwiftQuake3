// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Reads the snapshots that have come in and moves to the pair around this frame's time
    /// (`CG_ProcessSnapshots`, `cg_snapshot.c`).
    ///
    /// The first active snapshot becomes the current one; after that each snapshot becomes the next, and
    /// replaces the current one once the frame's time reaches it. The frame's time is held back to the current
    /// snapshot's.
    ///
    /// - Throws: `EngineError.drop(_:)` when the snapshots go backwards, or an entity's work fails.
    mutating func processSnapshots() throws(EngineError) {
        let latest = services.currentSnapshotNumber()
        view.latestSnapshotTime = latest.serverTime
        if latest.number != view.latestSnapshotNumber {
            if latest.number < view.latestSnapshotNumber {
                throw error("CG_ProcessSnapshots: n < cg.latestSnapshotNum")
            }
            view.latestSnapshotNumber = latest.number
        }
        while view.snapshot == nil {
            guard let snapshot = try readNextSnapshot() else { return }
            if snapshot.flags & Self.notActiveFlag == 0 { try setInitialSnapshot(snapshot) }
        }
        while true {
            if view.nextSnapshot == nil {
                guard let snapshot = try readNextSnapshot() else { break }
                setNextSnapshot(snapshot)
                if snapshot.serverTime < view.snapshot?.serverTime ?? 0 {
                    throw error("CG_ProcessSnapshots: Server time went backwards")
                }
            }
            if let current = view.snapshot, let next = view.nextSnapshot,
                view.time >= current.serverTime && view.time < next.serverTime
            {
                break
            }
            try transitionSnapshot()
        }
        guard let current = view.snapshot else { throw error("CG_ProcessSnapshots: cg.snap == NULL") }
        if view.time < current.serverTime { view.time = current.serverTime }
        if let next = view.nextSnapshot, next.serverTime <= view.time {
            throw error("CG_ProcessSnapshots: cg.nextSnap->serverTime <= cg.time")
        }
    }

    /// Returns the next snapshot the client still has, skipping those it lost (`CG_ReadNextSnapshot`).
    ///
    /// - Returns: The snapshot, or `nil` when there is no newer one.
    /// - Throws: `EngineError` when the client can't give it.
    private mutating func readNextSnapshot() throws(EngineError) -> ClientGameSnapshot? {
        if view.latestSnapshotNumber > level.processedSnapshotNumber + 1000 {
            print(
                "WARNING: CG_ReadNextSnapshot: way out of range, %i > %i", .integer(view.latestSnapshotNumber),
                .integer(level.processedSnapshotNumber))
        }
        while level.processedSnapshotNumber < view.latestSnapshotNumber {
            level.processedSnapshotNumber += 1
            if let snapshot = try services.snapshot(level.processedSnapshotNumber) {
                addLagometerSnapshotInformation(snapshot)
                return snapshot
            }
            addLagometerSnapshotInformation(nil)
        }
        return nil
    }

    /// Makes a snapshot the current one at the start, setting up every entity in it without interpolation
    /// (`CG_SetInitialSnapshot`, `cg_snapshot.c`).
    ///
    /// - Parameter snapshot: The snapshot.
    /// - Throws: `EngineError` when a server command or an entity's events fail.
    private mutating func setInitialSnapshot(_ snapshot: ClientGameSnapshot) throws(EngineError) {
        var snapshot = snapshot
        let client = Int(snapshot.player.clientNumber)
        snapshot.player.write(into: &entities[client].currentState, snapping: false)
        view.snapshot = snapshot
        buildSolidList()
        try runServerCommands(upTo: snapshot.serverCommandSequence)
        respawn()
        for state in snapshot.entities {
            let index = Int(state.number)
            entities[index].currentState = state
            entities[index].isInterpolated = false
            entities[index].isCurrentValid = true
            try resetEntity(index)
            try checkEvents(index)
        }
    }

    /// Makes the next snapshot the current one, moving every entity in it to its next state
    /// (`CG_TransitionSnapshot`, `cg_snapshot.c`).
    ///
    /// - Throws: `EngineError` when there are not two snapshots, or a server command or event fails.
    private mutating func transitionSnapshot() throws(EngineError) {
        guard let old = view.snapshot else { throw error("CG_TransitionSnapshot: NULL cg.snap") }
        guard let next = view.nextSnapshot else { throw error("CG_TransitionSnapshot: NULL cg.nextSnap") }
        try runServerCommands(upTo: next.serverCommandSequence)
        for state in old.entities { entities[Int(state.number)].isCurrentValid = false }
        var snapshot = next
        let client = Int(snapshot.player.clientNumber)
        snapshot.player.write(into: &entities[client].currentState, snapping: false)
        entities[client].isInterpolated = false
        view.snapshot = snapshot
        for state in snapshot.entities {
            let index = Int(state.number)
            try transitionEntity(index)
            entities[index].snapshotTime = snapshot.serverTime
        }
        view.nextSnapshot = nil
        let state = snapshot.player
        if (state.entityFlags ^ old.player.entityFlags) & EntityFlags.teleported.rawValue != 0 {
            view.isThisFrameTeleport = true
        }
        if view.isDemoPlayback || state.flags.contains(.follow) || variable(.noPrediction).integer != 0
            || variable(.synchronousClients).integer != 0
        {
            try transitionPlayerState(state, from: old.player)
        }
    }

    /// Makes a snapshot the next one, marking which entities can be drawn between it and the current one
    /// (`CG_SetNextSnap`, `cg_snapshot.c`).
    ///
    /// - Parameter snapshot: The snapshot.
    private mutating func setNextSnapshot(_ snapshot: ClientGameSnapshot) {
        var snapshot = snapshot
        snapshot.player.write(into: &entities[Int(snapshot.player.clientNumber)].nextState, snapping: false)
        if let current = view.snapshot { entities[Int(current.player.clientNumber)].isInterpolated = true }
        view.nextSnapshot = snapshot
        let teleport = EntityFlags.teleported.rawValue
        for state in snapshot.entities {
            let index = Int(state.number)
            entities[index].nextState = state
            entities[index].isInterpolated =
                entities[index].isCurrentValid
                && (entities[index].currentState.entityFlags ^ state.entityFlags) & teleport == 0
        }
        let current = view.snapshot
        view.isNextFrameTeleport =
            current.map { (snapshot.player.entityFlags ^ $0.player.entityFlags) & teleport != 0 }
            ?? false
        if snapshot.player.clientNumber != current?.player.clientNumber { view.isNextFrameTeleport = true }
        if (snapshot.flags ^ (current?.flags ?? 0)) & Self.serverCountFlag != 0 { view.isNextFrameTeleport = true }
        buildSolidList()
    }

    /// Moves an entity to its next state, resetting it when it can't be drawn between the two
    /// (`CG_TransitionEntity`, `cg_snapshot.c`).
    ///
    /// - Parameter index: The entity's slot.
    /// - Throws: `EngineError` when its events fail.
    private mutating func transitionEntity(_ index: Int) throws(EngineError) {
        entities[index].currentState = entities[index].nextState
        entities[index].isCurrentValid = true
        if !entities[index].isInterpolated { try resetEntity(index) }
        entities[index].isInterpolated = false
        try checkEvents(index)
    }

    /// Puts an entity where its state says, forgetting its old event when it has been away a while
    /// (`CG_ResetEntity`, `cg_snapshot.c`).
    ///
    /// - Parameter index: The entity's slot.
    /// - Throws: `EngineError.drop(_:)` when a player's animation is out of range.
    private mutating func resetEntity(_ index: Int) throws(EngineError) {
        if entities[index].snapshotTime < view.time - Self.eventValidTime { entities[index].previousEvent = 0 }
        entities[index].trailTime = view.snapshot?.serverTime ?? 0
        entities[index].lerpOrigin = entities[index].currentState.origin
        entities[index].lerpAngles = entities[index].currentState.angles
        if entities[index].currentState.entityType == EntityType.player.rawValue { try resetPlayerEntity(index) }
    }

    /// The snapshot flag of a snapshot taken while the client was not yet in the game (`SNAPFLAG_NOT_ACTIVE`).
    static let notActiveFlag: Int32 = 2

    /// The snapshot flag that changes with each map the server loads (`SNAPFLAG_SERVERCOUNT`).
    static let serverCountFlag: Int32 = 4

    /// The milliseconds an entity's event stays new (`EVENT_VALID_MSEC`).
    static let eventValidTime: Int32 = 300
}
