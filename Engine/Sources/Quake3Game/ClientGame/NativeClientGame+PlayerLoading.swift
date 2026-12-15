// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Loads a player's media, falling back to the default model, then their sounds, and resets the entities
    /// that draw them (`CG_LoadClientInfo`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - information: The player.
    ///   - client: The player's slot, or `nil` for a new player not yet in one. id works the slot out from the
    ///     player's address, which for a new player is on the stack and matches no entity.
    /// - Throws: `EngineError.drop(_:)` when the default model fails too, or `cg_buildScript` is on and the
    ///   player's own fails.
    mutating func loadClientInformation(_ information: inout ClientInformation, client: Int32?) throws(EngineError) {
        var teamName = ""
        var isModelLoaded = true
        if try !registerModel(
            &information, model: information.modelName, skin: information.skinName, head: information.headModelName,
            headSkin: information.headSkinName, teamName: teamName)
        {
            if isBuildingScript {
                throw error(
                    "CG_RegisterClientModelname( %s, %s, %s, %s %s ) failed", .string(information.modelName),
                    .string(information.skinName), .string(information.headModelName),
                    .string(information.headSkinName), .string(teamName))
            }
            if level.gameType >= GameType.team.rawValue {
                teamName = information.team == Int32(Team.blue.rawValue) ? Self.blueTeamName : Self.redTeamName
                if try !registerModel(
                    &information, model: Self.defaultModel, skin: information.skinName, head: Self.defaultModel,
                    headSkin: information.skinName, teamName: teamName)
                {
                    throw error(
                        "DEFAULT_TEAM_MODEL / skin (%s/%s) failed to register", .string(Self.defaultModel),
                        .string(information.skinName))
                }
            } else if try !registerModel(
                &information, model: Self.defaultModel, skin: "default", head: Self.defaultModel,
                headSkin: "default", teamName: teamName)
            {
                throw error("DEFAULT_MODEL (%s) failed to register", .string(Self.defaultModel))
            }
            isModelLoaded = false
        }

        information.hasNewAnimations = false
        if information.torsoModel != 0,
            services.interpolateTag(
                of: information.torsoModel, from: 0, to: 0, fraction: 1, named: "tag_flag") != nil
        {
            information.hasNewAnimations = true
        }

        let folder = information.modelName
        let fallback = Self.defaultModel
        for (index, name) in Self.customSoundNames.enumerated() {
            let file = String(gameBytes: name.gameBytes.dropFirst())
            information.sounds[index] = 0
            if isModelLoaded {
                information.sounds[index] = try sound("sound/player/\(folder)/\(file)")
            }
            if information.sounds[index] == 0 {
                information.sounds[index] = try sound("sound/player/\(fallback)/\(file)")
            }
        }

        information.isDeferred = false
        guard let client else { return }
        // id's player is in its slot already; the entities' reset reads the new animations there.
        level.clients[Int(client)] = information
        for index in entities.indices
        where entities[index].currentState.clientNumber == client
            && entities[index].currentState.entityType == Int32(EntityType.player.rawValue)
        {
            try resetPlayerEntity(index)
        }
    }

    /// Loads the players who were given another's media, unless the engine's memory is low
    /// (`CG_LoadDeferredPlayers`, `cg_players.c`).
    ///
    /// - Throws: `EngineError.drop(_:)` when a player's default model fails to load.
    mutating func loadDeferredPlayers() throws(EngineError) {
        for index in 0..<max(0, min(Int(level.maximumClients), Self.clientCount)) {
            guard level.clients[index].isValid, level.clients[index].isDeferred else { continue }
            if services.memoryRemaining() < 4_000_000 {
                print("Memory is low.  Using deferred model.\n")
                level.clients[index].isDeferred = false
                continue
            }
            var information = level.clients[index]
            try loadClientInformation(&information, client: Int32(index))
            level.clients[index] = information
        }
    }

    /// Loads the local player, then every other player in the game state, then lists the spectators
    /// (`CG_RegisterClients`, `cg_main.c`).
    ///
    /// - Throws: `EngineError` when drawing the loading screen fails, or a player's default model does.
    mutating func registerClients() throws(EngineError) {
        try showLoadingClient(view.clientNumber)
        try newClientInformation(view.clientNumber)
        for client in 0..<Int32(Self.clientCount) where client != view.clientNumber {
            if configurationString(GameConfigurationStrings.players + Int(client)).isEmpty { continue }
            try showLoadingClient(client)
            try newClientInformation(client)
        }
        buildSpectatorList()
    }
}
