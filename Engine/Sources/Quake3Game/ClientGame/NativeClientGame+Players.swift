// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Reads a player's configuration string into their slot, loading their media or sharing another slot's
    /// (`CG_NewClientInfo`, `cg_players.c`).
    ///
    /// With `cg_forceModel` everyone gets the local player's model, or Sarge in team games. A player whose model
    /// no other slot has is loaded now, or deferred while playing when `cg_deferPlayers` is on, or when the
    /// engine's memory is low.
    ///
    /// - Parameter client: The player's client number.
    /// - Throws: `EngineError.drop(_:)` when even the default model fails to load.
    mutating func newClientInformation(_ client: Int32) throws(EngineError) {
        let text = configurationString(GameConfigurationStrings.players + Int(client))
        if text.isEmpty {
            level.clients[Int(client)] = ClientInformation()
            return
        }
        func value(_ key: String) -> String { Self.value(of: key, in: text) }
        var information = ClientInformation()
        information.name = Self.limited(value("n"), to: Self.nameCapacity)
        information.colour1 = Self.colour(from: value("c1"))
        information.colour2 = Self.colour(from: value("c2"))
        information.botSkill = value("skill").bytecodeInteger
        information.handicap = value("hc").bytecodeInteger
        information.wins = value("w").bytecodeInteger
        information.losses = value("l").bytecodeInteger
        information.team = value("t").bytecodeInteger
        information.teamTask = value("tt").bytecodeInteger
        information.isTeamLeader = value("tl").bytecodeInteger != 0
        information.redTeam = Self.limited(value("g_redteam"), to: Self.teamNameLength)
        information.blueTeam = Self.limited(value("g_blueteam"), to: Self.teamNameLength)

        let isForced = variable(.forceModel).integer != 0
        let isTeamGame = level.gameType >= GameType.team.rawValue
        (information.modelName, information.skinName) = modelAndSkin(
            value("model"), isForced: isForced, isTeamGame: isTeamGame, localVariable: "model")
        (information.headModelName, information.headSkinName) = modelAndSkin(
            value("hmodel"), isForced: isForced, isTeamGame: isTeamGame, localVariable: "headmodel")

        if !scanForExistingInformation(&information) {
            let isMemoryLow = services.memoryRemaining() < 4_000_000
            if isMemoryLow
                || (variable(.deferPlayers).integer != 0 && !isBuildingScript && !view.isLoading)
            {
                try setDeferredInformation(&information)
                if isMemoryLow {
                    print("Memory is low.  Using deferred model.\n")
                    information.isDeferred = false
                }
            } else {
                try loadClientInformation(&information, client: nil)
            }
        }
        information.isValid = true
        level.clients[Int(client)] = information
    }

    /// Returns a player's model and skin from their `model` or `hmodel` value, or the forced ones.
    ///
    /// - Parameters:
    ///   - text: The value, `model` or `model/skin`.
    ///   - isForced: Whether `cg_forceModel` is on.
    ///   - isTeamGame: Whether the game is a team game.
    ///   - localVariable: The local player's variable used when forced outside team games.
    /// - Returns: The model's and the skin's names.
    private func modelAndSkin(
        _ text: String, isForced: Bool, isTeamGame: Bool, localVariable: String
    ) -> (model: String, skin: String) {
        let capacity = Self.pathCapacity
        guard isForced else {
            let model = Self.limited(text, to: capacity).gameBytes
            guard let slash = model.firstIndex(of: UInt8(ascii: "/")) else {
                return (String(gameBytes: model), "default")
            }
            return (
                String(gameBytes: model[..<slash]), Self.limited(String(gameBytes: model[(slash + 1)...]), to: capacity)
            )
        }
        var result: (model: String, skin: String)
        if isTeamGame {
            result = (Self.defaultModel, "default")
            if let slash = text.gameBytes.firstIndex(of: UInt8(ascii: "/")) {
                result.skin = Self.limited(String(gameBytes: text.gameBytes[(slash + 1)...]), to: capacity)
            }
        } else {
            let local = Self.limited(services.variableText(localVariable), to: capacity).gameBytes
            if let slash = local.firstIndex(of: UInt8(ascii: "/")) {
                result = (String(gameBytes: local[..<slash]), String(gameBytes: local[(slash + 1)...]))
            } else {
                result = (String(gameBytes: local), "default")
            }
        }
        return result
    }

    /// Copies the media of another loaded slot with the same model, skins and team names, if there is one
    /// (`CG_ScanForExistingClientInfo`, `cg_players.c`).
    ///
    /// - Parameter information: The new player.
    /// - Returns: `true` if media were copied; otherwise, `false`.
    private func scanForExistingInformation(_ information: inout ClientInformation) -> Bool {
        for index in 0..<max(0, min(Int(level.maximumClients), Self.clientCount)) {
            let match = level.clients[index]
            guard match.isValid, !match.isDeferred else { continue }
            if information.modelName.matchesIgnoringCase(match.modelName)
                && information.skinName.matchesIgnoringCase(match.skinName)
                && information.headModelName.matchesIgnoringCase(match.headModelName)
                && information.headSkinName.matchesIgnoringCase(match.headSkinName)
                && information.blueTeam.matchesIgnoringCase(match.blueTeam)
                && information.redTeam.matchesIgnoringCase(match.redTeam)
                && (level.gameType < GameType.team.rawValue || information.team == match.team)
            {
                information.isDeferred = false
                Self.copyModel(from: match, to: &information)
                return true
            }
        }
        return false
    }

    /// Gives a new player another slot's media until the scoreboard shows, or loads their own when a slot
    /// already shares their model (`CG_SetDeferredClientInfo`, `cg_players.c`).
    ///
    /// - Parameter information: The new player.
    /// - Throws: `EngineError.drop(_:)` when the default model fails to load.
    private mutating func setDeferredInformation(_ information: inout ClientInformation) throws(EngineError) {
        let count = max(0, min(Int(level.maximumClients), Self.clientCount))
        let isTeamGame = level.gameType >= GameType.team.rawValue
        for index in 0..<count {
            let match = level.clients[index]
            guard match.isValid, !match.isDeferred else { continue }
            if !information.skinName.matchesIgnoringCase(match.skinName)
                || !information.modelName.matchesIgnoringCase(match.modelName)
                || (isTeamGame && information.team != match.team)
            {
                continue
            }
            try loadClientInformation(&information, client: nil)
            return
        }
        if isTeamGame {
            for index in 0..<count {
                let match = level.clients[index]
                guard match.isValid, !match.isDeferred else { continue }
                if !information.skinName.matchesIgnoringCase(match.skinName) || information.team != match.team {
                    continue
                }
                information.isDeferred = true
                Self.copyModel(from: match, to: &information)
                return
            }
            try loadClientInformation(&information, client: nil)
            return
        }
        for index in 0..<count where level.clients[index].isValid {
            information.isDeferred = true
            Self.copyModel(from: level.clients[index], to: &information)
            return
        }
        print("CG_SetDeferredClientInfo: no valid clients!\n")
        try loadClientInformation(&information, client: nil)
    }

    /// Copies a slot's media to another (`CG_CopyClientInfoModel`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - source: The slot with the media.
    ///   - target: The slot that gets them.
    private static func copyModel(from source: ClientInformation, to target: inout ClientInformation) {
        target.headOffset = source.headOffset
        target.footsteps = source.footsteps
        target.gender = source.gender
        target.legsModel = source.legsModel
        target.legsSkin = source.legsSkin
        target.torsoModel = source.torsoModel
        target.torsoSkin = source.torsoSkin
        target.headModel = source.headModel
        target.headSkin = source.headSkin
        target.modelIcon = source.modelIcon
        target.hasNewAnimations = source.hasNewAnimations
        target.animations = source.animations
        target.sounds = source.sounds
    }

    /// The size of id's buffer for a player's name, terminating zero included (`MAX_QPATH`, the size of
    /// `name` in `clientInfo_t`).
    static let nameCapacity = 64

    /// The size of id's buffers for a player's team names (`MAX_TEAMNAME`, `q_shared.h`).
    static let teamNameLength = 32
}
