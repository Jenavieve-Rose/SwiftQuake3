// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The work of one round of sending, in client order: what each due client gets.
enum SnapshotPlan: Sendable {
    /// The next part of a message too long for one packet, for the client in this slot.
    case fragment(client: Int)

    /// A snapshot, built and encoded by the parallel stages.
    case snapshot(SnapshotJob)

    /// A client whose state couldn't be read, which stops the frame when its turn comes.
    case failure(EngineError)
}

/// A round of sending prepared after the game's frame: the plans, the frozen scene and the shared settings.
///
/// ``GameBridge/prepareSnapshots(for:sendingFragments:in:)`` makes it with the module's memory; the parallel stages
/// read it; ``GameBridge/applySnapshots(_:frames:messages:)`` sends the results in client order.
///
/// ```swift
/// let batch = try bridge.prepareSnapshots(for: due, sendingFragments: true, in: &game)
/// let frames = batch.jobs.map { SnapshotStage.sight(of: $0, in: batch.scene, sceneFailure: batch.sceneFailure) }
/// ```
struct SnapshotBatch: Sendable {
    /// What each due client gets, in client order.
    let plans: [SnapshotPlan]

    /// The level and the game's entities, or `nil` when no snapshot needs them or the scene couldn't be read.
    let scene: SnapshotScene?

    /// Why the scene couldn't be read, or `nil`.
    let sceneFailure: EngineError?

    /// How many entities had the wrong number and were mended, each of which is reported to developers.
    let mendedCount: Int

    /// The frame's shared settings.
    let settings: SnapshotSettings

    /// The snapshot jobs among the plans, in client order.
    var jobs: [SnapshotJob] {
        plans.compactMap { plan in
            if case .snapshot(let job) = plan { job } else { nil }
        }
    }
}

extension GameBridge {
    /// Returns the slots of the clients whose next message is due, in client order.
    ///
    /// - Returns: The slots of clients that aren't free and whose next snapshot time has come.
    func dueClients() -> [Int] {
        clients.indices.filter { clients[$0].connection != .free && time >= clients[$0].nextSnapshotTime }
    }

    /// Sends due clients their messages one after another (`SV_SendClientMessages`, `sv_snapshot.c`): the stages
    /// that may run in parallel run serially here.
    ///
    /// The server's frame runs the same steps with the stages in parallel when `com_parallel` is set; the shutdown
    /// path uses this.
    ///
    /// ```swift
    /// try bridge.sendMessages(to: [client], sendingFragments: false, in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - due: The clients' slots, in order.
    ///   - isSendingFragments: Whether a client with part of a long message unsent gets that part instead of a
    ///     snapshot, as in a frame; a final message sends a snapshot whatever is left.
    ///   - game: The game module.
    /// - Throws: `EngineError.drop` when a client's state or an entity can't be read or a message can't be
    ///   written, and `EngineError.fatal` when the store of entities wraps.
    func sendMessages<Game: GameModule & ~Copyable>(
        to due: [Int], sendingFragments isSendingFragments: Bool, in game: inout Game
    ) throws(EngineError) {
        let batch = prepareSnapshots(for: due, sendingFragments: isSendingFragments, in: &game)
        let sights = batch.jobs.map { SnapshotStage.sight(of: $0, in: batch.scene, sceneFailure: batch.sceneFailure) }
        let frames = numberEntities(of: batch.jobs, sights: sights)
        let messages = Self.encodingInputs(frames).map { SnapshotStage.encode($0, settings: batch.settings) }
        try applySnapshots(batch, frames: frames, messages: messages)
    }

    /// Returns what the due clients need from the module, with the scene their snapshots are built from frozen.
    ///
    /// Entities whose numbers are wrong are mended first, as `SV_AddEntitiesVisibleFromPoint` (`sv_snapshot.c`)
    /// mends them while it looks. A failure is kept in the batch and thrown when its client's turn comes.
    ///
    /// - Parameters:
    ///   - due: The clients' slots, in order.
    ///   - isSendingFragments: Whether a client with part of a long message unsent gets that part.
    ///   - game: The game module.
    /// - Returns: The batch.
    func prepareSnapshots<Game: GameModule & ~Copyable>(
        for due: [Int], sendingFragments isSendingFragments: Bool, in game: inout Game
    ) -> SnapshotBatch {
        let plans = due.map { client in
            if isSendingFragments, clients[client].channel.channel.hasUnsentFragments {
                return SnapshotPlan.fragment(client: client)
            }
            return plan(for: client, in: game)
        }
        var scene: SnapshotScene?
        var sceneFailure: EngineError?
        var mendedCount = 0
        let needsScene = plans.contains { plan in
            if case .snapshot(let job) = plan { job.player != nil } else { false }
        }
        if needsScene, state != .dead, let world = world.take() {
            do {
                mendedCount = try mendEntityNumbers(in: &game)
                scene = try SnapshotScene(world: world, layout: layout, in: game)
            } catch {
                sceneFailure = error
            }
            self.world = consume world
        }
        let settings = SnapshotSettings(
            time: time, serverBit: snapshots.serverBit, padCount: Int(max(variables.integer("sv_padPackets"), 0)),
            entityCapacity: snapshots.entityCapacity, baselines: baselines)
        return SnapshotBatch(
            plans: plans, scene: scene, sceneFailure: sceneFailure, mendedCount: mendedCount, settings: settings)
    }

    /// Returns the plan for one client's snapshot, read from the client and the module.
    ///
    /// - Parameters:
    ///   - client: The client's slot.
    ///   - game: The game module.
    /// - Returns: The client's job, or a failure when its player state or entity can't be read.
    private func plan<Game: GameState & ~Copyable>(for client: Int, in game: borrowing Game) -> SnapshotPlan {
        let sequence = clients[client].channel.channel.outgoingSequence
        let mask = ClientFrame.count - 1
        var frame = clients[client].frames[Int(sequence) & mask]
        frame.hiddenAreas = [UInt8](repeating: 0, count: SnapshotBuilder.areaByteLimit)
        frame.entities = []
        var player: PlayerState?
        var isBot = false
        if clients[client].hasEntity, clients[client].connection != .zombie {
            do { player = game.playerState(at: try game.playerHandle(client, in: layout)) } catch {
                return .failure(.drop("\(error)"))
            }
        }
        if clients[client].hasEntity, let entity = try? game.entity(client, in: layout) {
            isBot = game.flags(of: entity).contains(.bot)
        }
        let acknowledged = clients[client].reliableAcknowledge
        let latest = clients[client].reliableSequence
        let commands =
            acknowledged < latest
            ? (acknowledged &+ 1...latest).map { ReliableCommand(number: $0, text: clients[client][command: $0]) } : []
        let request = clients[client].deltaMessage
        return .snapshot(
            SnapshotJob(
                client: client, name: clients[client].name, frame: frame, player: player, isBot: isBot,
                sequence: sequence, deltaMessage: request, requestedFrame: clients[client].frames[Int(request) & mask],
                isActive: clients[client].connection == .active, isRateDelayed: clients[client].isRateDelayed,
                lastClientCommand: clients[client].lastClientCommand, commands: commands, reliableSequence: latest))
    }

    /// Returns each snapshot with its entities given places in the store shared by all clients, in client order
    /// (`svs.nextSnapshotEntities`, `sv_snapshot.c`).
    ///
    /// id counts entities into one ring as it builds each client's snapshot, so a frame's first entity depends on
    /// the clients before it. Numbering stops at the first client whose snapshot failed, as the frame stops there.
    ///
    /// - Parameters:
    ///   - jobs: The snapshot jobs, in client order.
    ///   - sights: Each job's frame from ``SnapshotStage/sight(of:in:sceneFailure:)``.
    /// - Returns: Each job's numbered snapshot, or why it failed; after a failure, the same failure.
    func numberEntities(
        of jobs: [SnapshotJob], sights: [Result<ClientFrame, EngineError>]
    ) -> [Result<NumberedSnapshot, EngineError>] {
        var failure: EngineError?
        return zip(jobs, sights).map { job, sight in
            if let failure { return .failure(failure) }
            var frame: ClientFrame
            switch sight {
            case .success(let built): frame = built
            case .failure(let error):
                failure = error
                return .failure(error)
            }
            if job.player != nil {
                frame.firstEntity = snapshots.nextEntity
                snapshots.nextEntity += frame.entities.count
                if snapshots.nextEntity >= SnapshotBuilder.entityCounterLimit {
                    let wrapped = EngineError.fatal("svs.nextSnapshotEntities wrapped")
                    failure = wrapped
                    return .failure(wrapped)
                }
            }
            return .success(NumberedSnapshot(job: job, frame: frame, storedEntityCount: snapshots.nextEntity))
        }
    }

    /// Returns the numbered snapshots to encode: every one that didn't fail, except bots'.
    ///
    /// - Parameter frames: The numbered snapshots from ``numberEntities(of:sights:)``.
    /// - Returns: The snapshots, in client order.
    static func encodingInputs(_ frames: [Result<NumberedSnapshot, EngineError>]) -> [NumberedSnapshot] {
        frames.compactMap { frame in
            guard case .success(let snapshot) = frame, !snapshot.job.isBot else { return nil }
            return snapshot
        }
    }
}
