// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// One client's snapshot to build and encode, with everything of the client's that the parallel stages read.
///
/// The server makes a job for each client due a snapshot after the game's frame, in client order, from the client
/// as it is then. The stages in ``SnapshotStage`` read only the job, the frame's ``SnapshotScene`` and its
/// ``SnapshotSettings``, so each client's work can run at the same time as the others'. The results are put back in
/// client order (D-11).
///
/// ```swift
/// let frame = SnapshotStage.sight(of: job, in: scene, sceneFailure: nil)
/// ```
struct SnapshotJob: Sendable {
    /// The client's slot.
    let client: Int

    /// The client's name, for the server's messages.
    let name: String

    /// The frame the snapshot goes into, with its areas cleared and no entities, as id's
    /// `SV_BuildClientSnapshot` (`sv_snapshot.c`) starts it; the rest is what the client's last snapshot in that place
    /// left.
    let frame: ClientFrame

    /// The client's player state, or `nil` when the client has no entity yet or is a zombie, whose snapshot is
    /// built no further.
    let player: PlayerState?

    /// A Boolean value that indicates whether the client is a bot, which is sent nothing.
    let isBot: Bool

    /// The number of the message the snapshot goes in (`netchan.outgoingSequence`).
    let sequence: Int32

    /// The number of the message whose snapshot the client asked for changes against, or 0 or less for a whole one
    /// (`deltaMessage`).
    let deltaMessage: Int32

    /// The frame of the message ``deltaMessage`` names, as it was before this snapshot was built.
    let requestedFrame: ClientFrame

    /// A Boolean value that indicates whether the client is in the game, rather than only connected or loading.
    let isActive: Bool

    /// A Boolean value that indicates whether the client's rate held back its last snapshot.
    let isRateDelayed: Bool

    /// The number of the last command the server had from the client, which the message starts with.
    let lastClientCommand: Int32

    /// The reliable commands the client hasn't acknowledged, oldest first, each with its number.
    let commands: [ReliableCommand]

    /// The number of the last reliable command, which the server counts as sent with this message.
    let reliableSequence: Int32
}

/// A reliable command and its number, as a message carries it (`svc_serverCommand`).
struct ReliableCommand: Sendable {
    /// The command's number.
    let number: Int32

    /// The command's text.
    let text: String
}

/// What every snapshot of a frame shares: the server's own state as the frame left it.
struct SnapshotSettings: Sendable {
    /// The server's time, in milliseconds.
    let time: Int32

    /// The bit that marks snapshots of this level, which changes on each restart (`svs.snapFlagServerBit`).
    let serverBit: Int32

    /// The number of empty commands to pad each snapshot with (`sv_padPackets`).
    let padCount: Int

    /// The number of entities the server can remember across all clients (`svs.numSnapshotEntities`).
    let entityCapacity: Int

    /// The states that new entities are sent against, by number, or `nil` where the level made none.
    let baselines: [EntityState?]
}

/// A client's snapshot once its entities are numbered, ready to encode.
struct NumberedSnapshot: Sendable {
    /// The client's job.
    let job: SnapshotJob

    /// The built frame, with its first entity's number.
    let frame: ClientFrame

    /// The count of entities the server has stored across all clients once this snapshot's are
    /// (`svs.nextSnapshotEntities`), which says whether the frame asked for changes against is still remembered.
    let storedEntityCount: Int
}

/// A client's encoded message, and what the server prints about it.
struct EncodedSnapshot: Sendable {
    /// The message: the last command, the reliable commands, and the snapshot.
    let message: MessageWriter

    /// The lines printed for developers while the snapshot was encoded, in order.
    let notes: [String]
}

/// The parallel stages of sending snapshots: pure functions of a job and the frame's shared, frozen state.
///
/// ``sight(of:in:sceneFailure:)`` finds what a client sees, and ``encode(_:settings:)`` writes its message.
/// Between them the server numbers each snapshot's entities in client order, as id's shared ring does.
enum SnapshotStage {
    /// Returns a client's frame with what it sees: its player, its areas and the entities in view
    /// (`SV_BuildClientSnapshot`, `sv_snapshot.c`).
    ///
    /// A client with no entity yet keeps the job's frame. Without a scene, because the server is shutting the
    /// level down, the client sees no area and no entity.
    ///
    /// - Parameters:
    ///   - job: The client's job.
    ///   - scene: The frame's scene, or `nil` when there is no level to see.
    ///   - sceneFailure: Why the scene couldn't be read, which the first client that needs it reports.
    /// - Returns: The frame, with its entities in increasing order of number but not yet numbered in the ring; or
    ///   `EngineError.drop` when the player's entity number is out of range, the scene failed, or an entity flagged
    ///   with a client mask is checked for a client of 32 or more.
    static func sight(
        of job: SnapshotJob, in scene: SnapshotScene?, sceneFailure: EngineError?
    ) -> Result<ClientFrame, EngineError> {
        var frame = job.frame
        guard let player = job.player else { return .success(frame) }
        frame.player = player
        let own = Int(player.clientNumber)
        guard 0..<EntityState.maximumCount ~= own else { return .failure(.drop("SV_SvEntityForGentity: bad gEnt")) }
        if let sceneFailure { return .failure(sceneFailure) }
        var view = SnapshotView(excluding: own)
        if let scene {
            var eye = player.origin
            eye.z += Float(player.viewHeight)
            do { try view.addEntities(visibleFrom: eye, to: player.clientNumber, in: scene) } catch {
                return .failure(error)
            }
            frame.areaByteCount = view.areaByteCount
            frame.entities = view.sortedNumbers().map { scene.entities[Int($0)].state }
        }
        frame.hiddenAreas = view.hiddenAreaBits()
        return .success(frame)
    }

    /// Returns a client's message: the last command it sent, the reliable commands it lacks, and the snapshot
    /// (`SV_SendClientSnapshot`, `SV_UpdateServerCommandsToClient` and `SV_WriteSnapshotToClient`, `sv_snapshot.c`).
    ///
    /// The snapshot is written as changes against the frame the client asked for when that frame is recent enough
    /// and its entities are still remembered; otherwise whole, with a note for developers saying why.
    ///
    /// - Parameters:
    ///   - snapshot: The client's numbered snapshot.
    ///   - settings: The frame's shared settings.
    /// - Returns: The message and the notes; a message that overflowed says so in its `failure`.
    static func encode(_ snapshot: NumberedSnapshot, settings: SnapshotSettings) -> EncodedSnapshot {
        let job = snapshot.job
        let frame = snapshot.frame
        var message = MessageWriter()
        var notes: [String] = []
        message.write(job.lastClientCommand)
        for command in job.commands {
            message.write(ServerMessageKind.command.rawValue)
            message.write(command.number)
            message.write(command.text)
        }
        let mask = ClientFrame.count - 1
        let request = job.deltaMessage
        // A client that asks for changes against the message being built gets them against the new frame, as id's
        // does: both name the same place.
        let requested = Int(request) & mask == Int(job.sequence) & mask ? frame : job.requestedFrame
        var previous: ClientFrame?
        var age: Int32 = 0
        if request <= 0 || !job.isActive {
            // The client asks for the whole snapshot.
        } else if job.sequence &- request >= Int32(ClientFrame.count - 3) {
            notes.append("\(job.name): Delta request from out of date packet.\n")
        } else if requested.firstEntity <= snapshot.storedEntityCount - settings.entityCapacity {
            notes.append("\(job.name): Delta request from out of date entities.\n")
        } else {
            previous = requested
            age = job.sequence &- request
        }
        var flags = settings.serverBit
        if job.isRateDelayed { flags |= SnapshotBuilder.rateDelayedFlag }
        if !job.isActive { flags |= SnapshotBuilder.notActiveFlag }
        message.write(ServerMessageKind.snapshot.rawValue)
        message.write(settings.time)
        message.write(UInt8(truncatingIfNeeded: age))
        message.write(UInt8(truncatingIfNeeded: flags))
        message.write(UInt8(truncatingIfNeeded: frame.areaByteCount))
        message.write(bytes: frame.hiddenAreas.prefix(frame.areaByteCount))
        message.write(frame.player, from: previous?.player ?? PlayerState())
        writeEntities(of: frame, from: previous, baselines: settings.baselines, in: &message)
        for _ in 0..<settings.padCount {
            message.write(ServerMessageKind.nothing.rawValue)
        }
        return EncodedSnapshot(message: message, notes: notes)
    }

    /// Writes a frame's entities as changes against an earlier frame's, or against the baselines
    /// (`SV_EmitPacketEntities`, `sv_snapshot.c`).
    ///
    /// Both lists are in increasing order of number, and are walked together: an entity in both is written as its
    /// changes, one only in the new frame against its baseline, and one only in the old frame as removed. The list
    /// ends with the number 1023.
    ///
    /// - Parameters:
    ///   - frame: The new frame.
    ///   - previous: The frame the client has, or `nil` for none.
    ///   - baselines: The level's baselines, by entity number.
    ///   - message: The message to write to.
    private static func writeEntities(
        of frame: ClientFrame, from previous: ClientFrame?, baselines: [EntityState?], in message: inout MessageWriter
    ) {
        let new = frame.entities
        let old = previous?.entities ?? []
        let none: Int32 = 9999
        var newIndex = 0
        var oldIndex = 0
        while newIndex < new.count || oldIndex < old.count {
            let newNumber = newIndex < new.count ? new[newIndex].number : none
            let oldNumber = oldIndex < old.count ? old[oldIndex].number : none
            if newNumber == oldNumber {
                message.write(new[newIndex], from: old[oldIndex])
                newIndex += 1
                oldIndex += 1
            } else if newNumber < oldNumber {
                // An entity that had no baseline is written against zeros, as id's cleared one is.
                message.write(new[newIndex], from: baselines[Int(newNumber)] ?? EntityState(), isForced: true)
                newIndex += 1
            } else {
                message.writeRemoval(ofEntity: oldNumber)
                oldIndex += 1
            }
        }
        message.write(Int32(EntityState.maximumCount - 1), width: MessageWriter.entityNumberWidth)
    }
}
