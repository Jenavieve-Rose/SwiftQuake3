// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Plays the local player's hit, pain, reward, lead, flag and limit sounds for a change of state
    /// (`CG_CheckLocalSounds`, `cg_playerstate.c`).
    ///
    /// - Parameters:
    ///   - state: The new state.
    ///   - old: The state before it.
    /// - Throws: `EngineError` when the pain sound fails.
    mutating func checkLocalSounds(_ state: PlayerState, old: PlayerState) throws(EngineError) {
        if state[.team] != old[.team] { return }
        let sounds = level.media.sounds
        let local = SoundChannel.localSound.rawValue
        let announcer = SoundChannel.announcer.rawValue
        if state[.hits] > old[.hits] {
            services.startLocalSound(sounds.hitSound, channel: local)
        } else if state[.hits] < old[.hits] {
            services.startLocalSound(sounds.hitTeamSound, channel: local)
        }
        if state[.health] < old[.health] - 1 && state[.health] > 0 {
            try painEvent(slot: Self.predictedSlot, health: state[.health])
        }
        if view.isIntermissionStarted { return }
        let shaders = level.media.shaders
        var isReward = false
        let rewards: [(PersistentStatistic, Int32, Int32)] = [
            (.captures, sounds.captureAwardSound, shaders.medalCapture),
            (.impressiveCount, sounds.impressiveSound, shaders.medalImpressive),
            (.excellentCount, sounds.excellentSound, shaders.medalExcellent),
            (.gauntletFragCount, sounds.humiliationSound, shaders.medalGauntlet),
            (.defendCount, sounds.defendSound, shaders.medalDefend),
            (.assistCount, sounds.assistSound, shaders.medalAssist),
        ]
        for (statistic, sound, shader) in rewards where state[statistic] != old[statistic] {
            pushReward(sound: sound, shader: shader, count: state[statistic])
            isReward = true
        }
        if state[.playerEvents] != old[.playerEvents] {
            let changed = state[.playerEvents] ^ old[.playerEvents]
            if changed & Self.deniedRewardEvent != 0 {
                services.startLocalSound(sounds.deniedSound, channel: announcer)
            } else if changed & Self.gauntletRewardEvent != 0 {
                services.startLocalSound(sounds.humiliationSound, channel: announcer)
            } else if changed & Self.holyShitEvent != 0 {
                services.startLocalSound(sounds.holyShitSound, channel: announcer)
            }
            isReward = true
        }
        if level.gameType >= GameType.team.rawValue {
            let flags: [Powerup] = [.redFlag, .blueFlag, .neutralFlag]
            if flags.contains(where: { state[$0] != old[$0] && state[$0] != 0 }) {
                services.startLocalSound(sounds.youHaveFlagSound, channel: announcer)
            }
        }
        if !isReward && screen.warmup == 0 && state[.rank] != old[.rank] && level.gameType < GameType.team.rawValue {
            if state[.rank] == 0 {
                addBufferedSound(sounds.takenLeadSound)
            } else if state[.rank] == Self.rankTiedFlag {
                addBufferedSound(sounds.tiedLeadSound)
            } else if old[.rank] & ~Self.rankTiedFlag == 0 {
                addBufferedSound(sounds.lostLeadSound)
            }
        }
        checkTimeLimitWarnings()
        checkFragLimitWarnings()
    }

    /// Puts a reward on the stack the screen shows, unless the stack is full (`pushReward`).
    ///
    /// - Parameters:
    ///   - sound: The reward's sound.
    ///   - shader: The reward's medal.
    ///   - count: How many the player has.
    private mutating func pushReward(sound: Int32, shader: Int32, count: Int32) {
        guard screen.rewardStack < Int32(ClientGameScreen.rewardStackSize - 1) else { return }
        screen.rewardStack += 1
        let index = Int(screen.rewardStack)
        screen.rewardSounds[index] = sound
        screen.rewardShaders[index] = shader
        screen.rewardCounts[index] = count
    }

    /// Announces sudden death, one minute and five minutes left.
    private mutating func checkTimeLimitWarnings() {
        guard level.timeLimit > 0 else { return }
        let sounds = level.media.sounds
        let announcer = SoundChannel.announcer.rawValue
        let elapsed = view.time - level.levelStartTime
        if view.timeLimitWarnings & 4 == 0 && elapsed > (level.timeLimit * 60 + 2) * 1000 {
            view.timeLimitWarnings |= 1 | 2 | 4
            services.startLocalSound(sounds.suddenDeathSound, channel: announcer)
        } else if view.timeLimitWarnings & 2 == 0 && elapsed > (level.timeLimit - 1) * 60 * 1000 {
            view.timeLimitWarnings |= 1 | 2
            services.startLocalSound(sounds.oneMinuteSound, channel: announcer)
        } else if level.timeLimit > 5 && view.timeLimitWarnings & 1 == 0
            && elapsed > (level.timeLimit - 5) * 60 * 1000
        {
            view.timeLimitWarnings |= 1
            services.startLocalSound(sounds.fiveMinuteSound, channel: announcer)
        }
    }

    /// Announces one, two and three frags left, outside the flag games.
    private mutating func checkFragLimitWarnings() {
        guard level.fragLimit > 0 && level.gameType < GameType.captureTheFlag.rawValue else { return }
        let sounds = level.media.sounds
        let highScore = level.firstScore
        if view.fragLimitWarnings & 4 == 0 && highScore == level.fragLimit - 1 {
            view.fragLimitWarnings |= 1 | 2 | 4
            addBufferedSound(sounds.oneFragSound)
        } else if level.fragLimit > 2 && view.fragLimitWarnings & 2 == 0 && highScore == level.fragLimit - 2 {
            view.fragLimitWarnings |= 1 | 2
            addBufferedSound(sounds.twoFragSound)
        } else if level.fragLimit > 3 && view.fragLimitWarnings & 1 == 0 && highScore == level.fragLimit - 3 {
            view.fragLimitWarnings |= 1
            addBufferedSound(sounds.threeFragSound)
        }
    }

    /// The `PERS_PLAYEREVENTS` bit of a denied reward (`PLAYEREVENT_DENIEDREWARD`).
    static let deniedRewardEvent: Int32 = 0x0001

    /// The `PERS_PLAYEREVENTS` bit of a gauntlet reward (`PLAYEREVENT_GAUNTLETREWARD`).
    static let gauntletRewardEvent: Int32 = 0x0002

    /// The `PERS_PLAYEREVENTS` bit of a holy-shit reward (`PLAYEREVENT_HOLYSHIT`).
    static let holyShitEvent: Int32 = 0x0004

    /// The bit of `PERS_RANK` that marks a tie (`RANK_TIED_FLAG`).
    static let rankTiedFlag: Int32 = 0x4000
}
