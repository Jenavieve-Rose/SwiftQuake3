// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
public import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The server's frame: the game's time, pings, timeouts and snapshots (`sv_main.c`), and shutting down
/// (`sv_init.c`).
extension GameServer {
    /// Runs the server for the milliseconds since the last frame (`SV_Frame`, `sv_main.c`).
    ///
    /// The game runs in steps of `1000 / sv_fps` milliseconds, keeping the time left over for the next frame. A
    /// dedicated server waits until a whole step has gone by; a listen server sends snapshots every frame. The bots
    /// think first on a listen server, after the pings on a dedicated one. Before the game runs, changed server or
    /// system information goes out as configstrings and the pings are worked out; after, silent clients are timed
    /// out and each client gets its snapshot, built in parallel when ``GameServer/isParallel`` is set.
    ///
    /// ```swift
    /// try await server.runFrame(milliseconds: 50)
    /// for packet in server.takeOutgoingPackets() { network.send(packet) }
    /// ```
    ///
    /// - Parameter milliseconds: The time since the last frame.
    /// - Throws: `EngineError` when the game module fails, and for an error that ends the level.
    public mutating func runFrame(milliseconds: Int32) async throws(EngineError) {
        if variables.integer("sv_killserver") != 0 {
            try shutDown("Server was killed.\n")
            try variables.set("sv_killserver", to: "0")
            return
        }
        guard variables.integer("sv_running") != 0, try !isPaused() else { return }
        if variables.integer("sv_fps") < 1 { try variables.set("sv_fps", to: "10") }
        let step = 1000 / variables.integer("sv_fps")
        bridge.timeResidual &+= milliseconds
        let isDedicated = variables.integer("dedicated") != 0
        if !isDedicated { try runBotFrame(time: time &+ bridge.timeResidual) }
        if isDedicated, bridge.timeResidual < step { return }
        if time > Self.timeLimit {
            try restart(because: "Restarting server due to time wrapping")
            return
        }
        if bridge.snapshots.nextEntity >= SnapshotBuilder.entityCounterLimit - bridge.snapshots.entityCapacity {
            try restart(because: "Restarting server due to numSnapshotEntities wrapping")
            return
        }
        if bridge.restartTime != 0, time >= bridge.restartTime {
            bridge.restartTime = 0
            bridge.add(ConsoleCommand(timing: .append, text: "map_restart 0\n"))
            return
        }
        try publishChangedInformation()
        try calculatePings()
        if isDedicated { try runBotFrame(time: time) }
        while bridge.timeResidual >= step {
            bridge.timeResidual &-= step
            time &+= step
            let time = time
            try withGame { game throws(EngineError) in try game.runFrame(levelTime: time) }
        }
        try checkTimeouts()
        try await sendClientMessages()
    }

    /// Sends each client whose time has come its next message (`SV_SendClientMessages`, `sv_snapshot.c`), with
    /// the snapshots built and encoded in parallel when ``isParallel`` is set (D-11).
    ///
    /// The module's memory and the world are read once into a frozen batch; each client's view and message are
    /// then pure work on the batch, all at once or one after another; the messages go out in client order. Both
    /// ways give the same bytes.
    ///
    /// - Throws: `EngineError.drop` when a client's state or an entity can't be read or a message can't be
    ///   written, and `EngineError.fatal` when the store of entities wraps.
    private mutating func sendClientMessages() async throws(EngineError) {
        let bridge = bridge
        let due = bridge.dueClients()
        guard !due.isEmpty else { return }
        let batch = try withGame { machine throws(EngineError) in
            bridge.prepareSnapshots(for: due, sendingFragments: true, in: &machine)
        }
        let scene = batch.scene
        let sceneFailure = batch.sceneFailure
        let sights = await ParallelStage.map(batch.jobs, isParallel: isParallel) { job in
            SnapshotStage.sight(of: job, in: scene, sceneFailure: sceneFailure)
        }
        let frames = bridge.numberEntities(of: batch.jobs, sights: sights)
        let settings = batch.settings
        let messages = await ParallelStage.map(GameBridge.encodingInputs(frames), isParallel: isParallel) { snapshot in
            SnapshotStage.encode(snapshot, settings: settings)
        }
        try bridge.applySnapshots(batch, frames: frames, messages: messages)
    }

    /// Returns `true` if the server pauses: `cl_paused` is set and at most one real client is connected; otherwise,
    /// `false` (`SV_CheckPaused`, `sv_main.c`).
    ///
    /// `sv_paused` is kept in step, for the client's display.
    ///
    /// - Returns: Whether this frame is skipped.
    /// - Throws: `EngineError.fatal` when there is no room for a variable.
    private mutating func isPaused() throws(EngineError) -> Bool {
        guard variables.integer("cl_paused") != 0 else { return false }
        let count = bridge.clients.count { $0.connection >= .connected && $0.address != .bot }
        if count > 1 {
            if variables.integer("sv_paused") != 0 { try variables.set("sv_paused", to: "0") }
            return false
        }
        if variables.integer("sv_paused") == 0 { try variables.set("sv_paused", to: "1") }
        return true
    }

    /// Shuts the server down and queues the next map, when a counter is about to wrap.
    ///
    /// - Parameter reason: What the clients are told.
    /// - Throws: `EngineError` when the game module fails while it shuts down.
    private mutating func restart(because reason: String) throws(EngineError) {
        try shutDown(reason)
        bridge.add(ConsoleCommand(timing: .append, text: "vstr nextmap\n"))
    }

    /// Sends changed server and system information to the clients as configstrings (`SV_Frame`, `sv_main.c`).
    ///
    /// - Throws: `EngineError` when the game module fails while a client is dropped, or an info string is too long.
    private mutating func publishChangedInformation() throws(EngineError) {
        let bridge = bridge
        if variables.modifiedFlags.contains(.serverInfo) {
            let server = variables.infoString(of: .serverInfo, size: .standard).text
            try withGame { machine throws(EngineError) in
                try bridge.setConfigurationString(server, at: ConfigurationStrings.serverInformation, in: &machine)
            }
            variables.modifiedFlags.remove(.serverInfo)
        }
        if variables.modifiedFlags.contains(.systemInfo) {
            let system = variables.infoString(of: .systemInfo, size: .big).text
            try withGame { machine throws(EngineError) in
                try bridge.setConfigurationString(system, at: ConfigurationStrings.systemInformation, in: &machine)
            }
            variables.modifiedFlags.remove(.systemInfo)
        }
    }

    /// Works out each client's ping from the messages it acknowledged, and tells the game (`SV_CalcPings`,
    /// `sv_main.c`).
    ///
    /// The ping is the mean time between sending a message and its acknowledgement, over the remembered messages
    /// that were acknowledged, at most 999. A client not in the world has 999, a bot 0; only the rest are written
    /// into their player states.
    ///
    /// - Throws: `EngineError.drop` when a player's state isn't in the module's memory.
    private mutating func calculatePings() throws(EngineError) {
        let bridge = bridge
        try withGame { machine throws(EngineError) in
            for client in bridge.clients.indices {
                bridge.clients[client].ping = 999
                guard bridge.clients[client].connection == .active, bridge.clients[client].hasEntity else { continue }
                if let entity = try? machine.entity(client, in: bridge.layout),
                    machine.flags(of: entity).contains(.bot)
                {
                    bridge.clients[client].ping = 0
                    continue
                }
                let acknowledged = bridge.clients[client].frames.filter { $0.messageAcknowledged > 0 }
                if !acknowledged.isEmpty {
                    let total = acknowledged.reduce(Int32(0)) { $0 &+ ($1.messageAcknowledged &- $1.messageSent) }
                    bridge.clients[client].ping = min(total / Int32(acknowledged.count), 999)
                }
                let player: GameEntityHandle
                do { player = try machine.playerHandle(client, in: bridge.layout) } catch {
                    throw .drop("\(error)")
                }
                machine.setPing(bridge.clients[client].ping, at: player)
            }
        }
    }

    /// The server time past which the server restarts rather than let it wrap, about 21 days.
    static let timeLimit: Int32 = 0x7000_0000
}
