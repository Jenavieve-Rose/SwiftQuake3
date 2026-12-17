// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
public import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// Shutting the server down (`sv_init.c`).
extension GameServer {
    /// Tells the clients why, stops the game and forgets the level and the clients (`SV_Shutdown`, `sv_init.c`).
    ///
    /// Nothing happens when the server isn't running. Each connected client gets the reason and `disconnect`
    /// twice, as a last snapshot each time, unless it is on the loopback, whose client is disconnected by the
    /// engine itself. Afterwards `sv_running` is 0 and the server starts afresh on the next spawn.
    ///
    /// ```swift
    /// try server.shutDown("Server quit\n")
    /// ```
    ///
    /// - Parameter reason: What the clients are told, ending in a line feed.
    /// - Throws: `EngineError` when the game module fails while it shuts down.
    public mutating func shutDown(_ reason: String) throws(EngineError) {
        guard variables.integer("sv_running") != 0 else { return }
        bridge.print("----- Server Shutdown -----\n")
        if game != nil {
            let bridge = bridge
            try withGame { game throws(EngineError) in try bridge.sendFinalMessage(reason, in: &game) }
        }
        try shutDownGame()
        bridge.world = nil
        bridge.state = .dead
        bridge.configurationStrings = ConfigurationStrings()
        bridge.baselines = [EntityState?](repeating: nil, count: EntityState.maximumCount)
        bridge.timeResidual = 0
        bridge.restartTime = 0
        bridge.serverID = 0
        bridge.restartedServerID = 0
        bridge.checksumFeed = 0
        bridge.checksumFeedServerID = 0
        bridge.isRestarting = false
        bridge.levelEntityText = ScriptTokenizer(bytes: [])
        bridge.bots.entityText = []
        bridge.clients = []
        bridge.time = 0
        bridge.nextHeartbeatTime = 0
        bridge.snapshots = SnapshotBuilder()
        try variables.set("sv_running", to: "0")
        try variables.set("ui_singlePlayerActive", to: "0")
        bridge.print("---------------------------\n")
    }
}

extension GameBridge {
    /// Sends every connected client the reason the server is going away, twice, ignoring rates
    /// (`SV_FinalMessage`, `sv_init.c`).
    ///
    /// - Parameters:
    ///   - reason: What the clients are told.
    ///   - game: The game module.
    /// - Throws: `EngineError` when the module fails.
    func sendFinalMessage<Game: GameModule & ~Copyable>(_ reason: String, in game: inout Game) throws(EngineError) {
        for _ in 0..<2 {
            for client in clients.indices where clients[client].connection >= .connected {
                if clients[client].address != .loopback {
                    try sendServerCommand("print \"\(reason)\"", to: client, in: &game)
                    try sendServerCommand("disconnect", to: client, in: &game)
                }
                clients[client].nextSnapshotTime = -1
                try sendMessages(to: [client], sendingFragments: false, in: &game)
            }
        }
    }
}
