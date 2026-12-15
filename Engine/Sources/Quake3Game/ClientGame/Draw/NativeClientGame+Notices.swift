// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Draws the recent team chat above the status bar on the team's colour, dropping lines older than
    /// `cg_teamChatTime` one a frame (`CG_DrawTeamInfo`, `cg_draw.c`).
    mutating func drawTeamInfo() {
        let height = min(variable(.teamChatHeight).integer, Int32(ClientGameLevel.teamChatLineCount))
        if height <= 0 { return }
        if level.teamLastChatPosition == level.teamChatPosition { return }
        let lineCount = ClientGameLevel.teamChatLineCount
        let oldest = Int(level.teamLastChatPosition % height) % lineCount
        if view.time - level.teamChatTimes[oldest] > variable(.teamChatTime).integer {
            level.teamLastChatPosition += 1
        }
        let tiny = Self.tinyCharacterSize
        let boxHeight = (level.teamChatPosition - level.teamLastChatPosition) * tiny
        var width: Int32 = 0
        for position in stride(from: level.teamLastChatPosition, to: level.teamChatPosition, by: 1) {
            width = max(width, Self.drawnLength(level.teamChatLines[Int(position % height) % lineCount]))
        }
        width = width * tiny + tiny * 2
        let colour: SIMD4<Float> =
            switch view.snapshot?.player[.team] {
            case Team.red.rawValue: [1, 0, 0, 0.33]
            case Team.blue.rawValue: [0, 0, 1, 0.33]
            default: [0, 1, 0, 0.33]
            }
        services.setColour(colour)
        drawPicture(
            x: 0, y: Float(Self.chatBottom - boxHeight), width: 640, height: Float(boxHeight),
            shader: level.media.shaders.teamStatusBar)
        services.setColour(nil)
        for position in stride(from: level.teamChatPosition - 1, through: level.teamLastChatPosition, by: -1) {
            drawString(
                x: tiny, y: Self.chatBottom - (level.teamChatPosition - position) * tiny,
                text: level.teamChatLines[Int(position % height) % lineCount], colour: [1, 1, 1, 1],
                isColourForced: false, hasShadow: false, characterWidth: tiny, characterHeight: tiny, maximumCount: 0)
        }
    }

    /// Draws the medal earned most recently, fading over three seconds, then the next waiting one with its
    /// announcement (`CG_DrawReward`, `cg_draw.c`).
    ///
    /// Ten or more of a medal draw one icon and the count; fewer draw an icon each.
    mutating func drawReward() {
        if variable(.drawRewards).integer == 0 { return }
        var colour = fadeColour(start: screen.rewardTime, total: Self.rewardTime)
        if colour == nil {
            guard screen.rewardStack > 0 else { return }
            for index in 0..<Int(screen.rewardStack) {
                screen.rewardSounds[index] = screen.rewardSounds[index + 1]
                screen.rewardShaders[index] = screen.rewardShaders[index + 1]
                screen.rewardCounts[index] = screen.rewardCounts[index + 1]
            }
            screen.rewardTime = view.time
            screen.rewardStack -= 1
            colour = fadeColour(start: screen.rewardTime, total: Self.rewardTime)
            services.startLocalSound(screen.rewardSounds[0], channel: SoundChannel.announcer.rawValue)
        }
        services.setColour(colour)
        let count = screen.rewardCounts[0]
        let size = Float(Self.iconSize - 4)
        if count >= 10 {
            drawPicture(
                x: Float(320 - Self.iconSize / 2), y: 56, width: size, height: size, shader: screen.rewardShaders[0])
            let text = QVMFormat.format("%d", arguments: [.integer(count)])
            drawString(
                x: (640 - Self.smallCharacterWidth * Self.drawnLength(text)) / 2, y: 56 + Self.iconSize, text: text,
                colour: colour ?? [1, 1, 1, 1], isColourForced: false, hasShadow: true,
                characterWidth: Self.smallCharacterWidth, characterHeight: Self.smallCharacterHeight, maximumCount: 0)
        } else {
            var x = Float(320 - count * Self.iconSize / 2)
            for _ in 0..<max(count, 0) {
                drawPicture(x: x, y: 56, width: size, height: size, shader: screen.rewardShaders[0])
                x += Float(Self.iconSize)
            }
        }
        services.setColour(nil)
    }

    /// Draws the spectator's banner, with how to join (`CG_DrawSpectator`, `cg_draw.c`).
    func drawSpectator() {
        drawBigString(x: 320 - 9 * 8, y: 440, text: "SPECTATOR", alpha: 1)
        if level.gameType == GameType.tournament.rawValue {
            drawBigString(x: 320 - 15 * 8, y: 460, text: "waiting to play", alpha: 1)
        } else if level.gameType >= GameType.team.rawValue {
            drawBigString(x: 320 - 39 * 8, y: 460, text: "press ESC and use the JOIN menu to play", alpha: 1)
        }
    }

    /// Draws the vote under way with its seconds left and tally, beeping when it changes
    /// (`CG_DrawVote`, `cg_draw.c`).
    mutating func drawVote() {
        if level.voteTime == 0 { return }
        if level.isVoteModified {
            level.isVoteModified = false
            services.startLocalSound(level.media.sounds.talkSound, channel: SoundChannel.localSound.rawValue)
        }
        let seconds = max((Self.voteTime - (view.time - level.voteTime)) / 1000, 0)
        let text = QVMFormat.format(
            "VOTE(%i):%s yes:%i no:%i",
            arguments: [.integer(seconds), .string(level.voteText), .integer(level.voteYes), .integer(level.voteNo)])
        drawSmallString(x: 0, y: 58, text: text, alpha: 1)
    }

    /// Draws the team's vote under way (`CG_DrawTeamVote`, `cg_draw.c`).
    ///
    /// The team is read from client slot 0, not the player's own, as in id.
    mutating func drawTeamVote() {
        let team: Int
        switch level.clients[0].team {
        case Team.red.rawValue: team = 0
        case Team.blue.rawValue: team = 1
        default: return
        }
        if level.teamVoteTimes[team] == 0 { return }
        if level.isTeamVoteModified[team] {
            level.isTeamVoteModified[team] = false
            services.startLocalSound(level.media.sounds.talkSound, channel: SoundChannel.localSound.rawValue)
        }
        let seconds = max((Self.voteTime - (view.time - level.teamVoteTimes[team])) / 1000, 0)
        let text = QVMFormat.format(
            "TEAMVOTE(%i):%s yes:%i no:%i",
            arguments: [
                .integer(seconds), .string(level.teamVoteTexts[team]), .integer(level.teamVoteYes[team]),
                .integer(level.teamVoteNo[team]),
            ])
        drawSmallString(x: 0, y: 90, text: text, alpha: 1)
    }

    /// Draws whom a spectator is following (`CG_DrawFollow`, `cg_draw.c`).
    ///
    /// - Returns: `true` if the player is following someone; otherwise, `false`.
    func drawFollow() -> Bool {
        guard let player = view.snapshot?.player, player.flags.contains(.follow) else { return false }
        drawBigString(x: 320 - 9 * 8, y: 24, text: "following", alpha: 1)
        let name = level.clients[Int(player.clientNumber) & (Self.clientCount - 1)].name
        let x = Float(0.5) * Float(640 - Self.giantCharacterWidth * Self.drawnLength(name))
        drawString(
            x: Int32(truncating: x), y: 40, text: name, colour: [1, 1, 1, 1], isColourForced: true, hasShadow: true,
            characterWidth: Self.giantCharacterWidth, characterHeight: Self.giantCharacterHeight, maximumCount: 0)
        return true
    }

    /// Draws the low- or no-ammunition warning (`CG_DrawAmmoWarning`, `cg_draw.c`).
    func drawAmmunitionWarning() {
        if variable(.drawAmmoWarning).integer == 0 || screen.lowAmmunitionWarning == 0 { return }
        let text = screen.lowAmmunitionWarning == 2 ? "OUT OF AMMO" : "LOW AMMO WARNING"
        drawBigString(x: 320 - Self.drawnLength(text) * Self.bigCharacterSize / 2, y: 64, text: text, alpha: 1)
    }

    /// The layout row the team chat's bottom line ends on (`CHATLOC_Y`).
    static let chatBottom: Int32 = 420

    /// How long a medal shows, in milliseconds (`REWARD_TIME`).
    static let rewardTime: Int32 = 3000

    /// How long a vote lasts, in milliseconds (`VOTE_TIME`).
    static let voteTime: Int32 = 30_000
}
