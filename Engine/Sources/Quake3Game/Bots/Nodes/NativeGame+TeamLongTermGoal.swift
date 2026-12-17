// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmnet.c (`BotGetLongTermGoal`: the order of its goals, `LTG_TEAMHELP` and
// `LTG_TEAMACCOMPANY`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Returns a bot's long-term goal for its team task or items (`BotGetLongTermGoal`, `ai_dmnet.c`).
    ///
    /// id writes every kind of team goal into this one function instead of a node each. The kinds go in id's
    /// order: helping and accompanying a team mate, defending a key area, killing someone, getting an item,
    /// camping, patrolling, then the flag goals of capture the flag; a bot with none, or one that retreats from
    /// a task that isn't the flag's, goes for items with ``itemLongTermGoal(_:travelFlags:)``. Each task tells
    /// whoever gave it when the bot starts, and some when it stops; Team Arena's goals are left out.
    ///
    /// ```swift
    /// let goal = try longTermGoal(client, travelFlags: state.travelFlags, retreat: false)
    /// ```
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - travelFlags: The travel types (`TFL_*`) the bot may use.
    ///   - retreat: Whether the bot is retreating.
    /// - Returns: The goal, or `nil` when the bot should stay where it is.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func longTermGoal(_ client: Int, travelFlags: Int32, retreat: Bool) throws(EngineError) -> BotGoal? {
        let kind = bots.states[client].team.longTermGoal
        if kind == .teamHelp, !retreat { return try helpTeammateGoal(client) }
        if kind == .teamAccompany, !retreat { return try accompanyTeammateGoal(client) }
        if kind == .defendKeyArea {
            let state = bots.states[client]
            let time = try areaTravelTime(
                from: state.area, origin: state.origin, to: state.team.goal.area,
                travelFlags: AASRouteFlags.default.rawValue)
            if Float(time) > state.timers.defendAwayRange { bots.states[client].timers.defendAway = 0 }
        }
        if kind == .defendKeyArea, !retreat, bots.states[client].timers.defendAway < bots.floatTime {
            return try defendKeyAreaGoal(client)
        }
        if kind == .kill, !retreat { return try killGoal(client, travelFlags: travelFlags) }
        if kind == .getItem, !retreat { return try getItemGoal(client) }
        if kind == .camp || kind == .campOrder, !retreat { return try campGoal(client) }
        if kind == .patrol, !retreat { return try patrolGoal(client) }
        if bots.gameType == GameType.captureTheFlag.rawValue {
            let flagGoal = try captureTheFlagGoal(client)
            if flagGoal.isHandled { return flagGoal.goal }
        }
        return try itemLongTermGoal(client, travelFlags: travelFlags)
    }

    /// Returns `true` if a bot's message about its new team task is due; otherwise, `false`
    /// (`bs->teammessage_time && bs->teammessage_time < FloatTime()`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: Whether to say it now.
    func isTeamMessageDue(_ client: Int) -> Bool {
        let time = bots.states[client].team.messageTime
        return time != 0 && time < bots.floatTime
    }

    /// Says a chat about a bot's team task, then optionally a voice chat and the affirmative gesture.
    ///
    /// id writes these steps out in each branch of `BotGetLongTermGoal`: `BotAI_BotInitialChat`,
    /// `trap_BotEnterChat`, `BotVoiceChatOnly`, `trap_EA_Action(ACTION_AFFIRMATIVE)`.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - type: The chat's type, such as `help_start`.
    ///   - variables: The chat's variables.
    ///   - target: The player told, for a tell; id passes 0 for the team.
    ///   - destination: Whom the chat goes to.
    ///   - voiceChat: The voice chat to send to `voiceTarget`, or `nil` for none.
    ///   - voiceTarget: The player for the voice chat, or -1 for the team.
    ///   - affirmative: Whether the bot also makes the affirmative gesture.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    mutating func sayTeamTask(
        _ client: Int, _ type: String, variables: [String], to target: Int, destination: BotChatDestination,
        voiceChat: String? = nil, voiceTarget: Int = -1, affirmative: Bool = false
    ) throws(EngineError) {
        try botInitialChat(client, type: type, variables: variables)
        try enterBotChat(bots.states[client].chatState, client: target, to: destination)
        if let voiceChat { try voiceChatOnly(client, to: voiceTarget, voiceChat) }
        if affirmative { try botAction(client, .affirmative) }
    }

    /// Moves a bot's team goal onto the team mate it helps or accompanies when the library knows where they are
    /// and the area has a way in (the end of `LTG_TEAMHELP` and `LTG_TEAMACCOMPANY`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - information: What the library knows of the team mate.
    /// - Throws: `EngineError` when the library fails.
    private mutating func followTeammate(_ client: Int, _ information: AASEntityInfo) throws(EngineError) {
        guard information.isValid else { return }
        let area = try botPointArea(information.origin)
        guard area != 0, try areaReachability(area) != 0 else { return }
        let teammate = bots.states[client].team.teammate
        bots.states[client].team.goal = bots.states[client].team.goal.following(
            entity: teammate, area: area, origin: information.origin)
    }

    /// Returns the goal of a bot helping a team mate (`LTG_TEAMHELP`).
    ///
    /// The bot stops after its time is up or after ten seconds of seeing the team mate, and waits within 100
    /// units of them.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The team mate's goal, or `nil` to stand still.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func helpTeammateGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let teammate = bots.states[client].team.teammate
        if isTeamMessageDue(client) {
            let name = try easyClientName(teammate, capacity: Self.botNetNameCapacity)
            let maker = bots.states[client].team.decisionMaker
            try sayTeamTask(
                client, "help_start", variables: [name], to: maker, destination: .tell, voiceChat: "yes",
                voiceTarget: maker, affirmative: true)
            bots.states[client].team.messageTime = 0
        }
        if bots.states[client].team.goalTime < bots.floatTime { bots.states[client].team.longTermGoal = nil }
        if bots.states[client].team.teammateVisibleTime < bots.floatTime - 10 {
            bots.states[client].team.longTermGoal = nil
        }
        let information = try botEntityInformation(teammate)
        if try botSees(client, entity: teammate) {
            let direction = information.origin - bots.states[client].origin
            if direction.dot(direction) < 100 * 100 {
                try resetBotAvoidReachabilities(bots.states[client].moveState)
                return nil
            }
        } else {
            bots.states[client].team.teammateVisibleTime = bots.floatTime
        }
        try followTeammate(client, information)
        return bots.states[client].team.goal
    }

    /// Returns the goal of a bot accompanying a team mate (`LTG_TEAMACCOMPANY`).
    ///
    /// Within its formation distance of a visible team mate the bot stays: it backs away when the team mate
    /// walks into it looking its way, crouches or gestures now and then, says it arrived, looks at the team mate
    /// for two seconds and then around, and goes for air when it needs it. It gives up after its time or after
    /// a minute without seeing the team mate.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The team mate's goal, or `nil` to stay where it is.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func accompanyTeammateGoal(_ client: Int) throws(EngineError) -> BotGoal? {
        let teammate = bots.states[client].team.teammate
        if isTeamMessageDue(client) {
            let name = try easyClientName(teammate, capacity: Self.botNetNameCapacity)
            let maker = bots.states[client].team.decisionMaker
            try sayTeamTask(
                client, "accompany_start", variables: [name], to: maker, destination: .tell, voiceChat: "yes",
                voiceTarget: maker, affirmative: true)
            bots.states[client].team.messageTime = 0
        }
        if bots.states[client].team.goalTime < bots.floatTime {
            let name = try easyClientName(teammate, capacity: Self.botNetNameCapacity)
            try sayTeamTask(client, "accompany_stop", variables: [name], to: teammate, destination: .tell)
            bots.states[client].team.longTermGoal = nil
        }
        let information = try botEntityInformation(teammate)
        if try botSees(client, entity: teammate) {
            bots.states[client].team.teammateVisibleTime = bots.floatTime
            let direction = information.origin - bots.states[client].origin
            let distance = bots.states[client].team.formationDistance
            if direction.dot(direction) < distance * distance {
                try stayWithTeammate(client, information)
                return nil
            }
        }
        try followTeammate(client, information)
        let goal = bots.states[client].team.goal
        if bots.states[client].team.teammateVisibleTime < bots.floatTime - 60 {
            let name = try easyClientName(teammate, capacity: Self.botNetNameCapacity)
            try sayTeamTask(client, "accompany_cannotfind", variables: [name], to: teammate, destination: .tell)
            bots.states[client].team.longTermGoal = nil
            bots.states[client].team.teammateVisibleTime = bots.floatTime
        }
        return goal
    }

    /// Keeps an accompanying bot near the team mate it has reached (the inside of `LTG_TEAMACCOMPANY`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - information: What the library knows of the team mate.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func stayWithTeammate(_ client: Int, _ information: AASEntityInfo) throws(EngineError) {
        try backAwayFromTeammate(client, information)
        try maybeCrouch(client)
        if try isSwimming(at: bots.states[client].origin) {
            bots.states[client].timers.attackCrouch = bots.floatTime - 1
        }
        if bots.states[client].timers.arrive < bots.floatTime - 2 {
            if bots.states[client].timers.arrive == 0 {
                try botGesture(client)
                let teammate = bots.states[client].team.teammate
                let name = try easyClientName(teammate, capacity: Self.botNetNameCapacity)
                try sayTeamTask(client, "accompany_arrive", variables: [name], to: teammate, destination: .tell)
                bots.states[client].timers.arrive = bots.floatTime
            } else if bots.states[client].timers.attackCrouch > bots.floatTime {
                try botCrouch(client)
            } else if random.fraction() < bots.states[client].thinkTime * 0.05 {
                try botGesture(client)
            }
        }
        if bots.states[client].timers.arrive > bots.floatTime - 2 {
            lookAlong(client, information.origin - bots.states[client].origin, halvingRoll: true)
        } else {
            try maybeLookAtRoamGoal(client)
        }
        let state = bots.states[client]
        if try goForAir(client, travelFlags: state.travelFlags, longTermGoal: state.team.goal, range: 400) {
            try resetBotLastAvoidReachability(state.moveState)
            bots.states[client].timers.nearbyGoal = bots.floatTime + 8
            try enter(.seekNearbyGoal, of: client, reason: "BotLongTermGoal: go for air")
            return
        }
        try resetBotAvoidReachabilities(state.moveState)
    }

    /// Backs a bot away from the team mate it accompanies when their boxes touch, the team mate isn't standing
    /// on it and looks its way.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - mate: What the library knows of the team mate.
    /// - Throws: `EngineError` when the library or another part of the bot AI fails.
    private mutating func backAwayFromTeammate(_ client: Int, _ mate: AASEntityInfo) throws(EngineError) {
        let bot = try botEntityInformation(bots.states[client].entity)
        guard bot.origin.z + bot.maxs.z > mate.origin.z + mate.mins.z,
            bot.origin.x + bot.maxs.x > mate.origin.x + mate.mins.x - 4,
            bot.origin.x + bot.mins.x < mate.origin.x + mate.maxs.x + 4,
            bot.origin.y + bot.maxs.y > mate.origin.y + mate.mins.y - 4,
            bot.origin.y + bot.mins.y < mate.origin.y + mate.maxs.y + 4,
            bot.origin.z + bot.maxs.z > mate.origin.z + mate.mins.z - 4,
            bot.origin.z + bot.mins.z < mate.origin.z + mate.maxs.z + 4
        else { return }
        var facing = GameMath.directions(of: mate.angles).forward
        facing.z = 0
        facing.normalize()
        var away = bots.states[client].origin - mate.origin
        away.normalize()
        guard facing.dot(away) > 0.7 else { return }
        try setUpForMovement(client)
        try moveBot(bots.states[client].moveState, direction: away, speed: 400, type: .walk)
    }

    /// Lets a waiting bot decide to crouch for a while, at most once every five seconds (the `croucher` lines of
    /// `LTG_TEAMACCOMPANY` and `LTG_CAMP`).
    ///
    /// The chance each frame is the bot's think time times its `CHARACTERISTIC_CROUCHER`; a crouch lasts 5 to
    /// 20 seconds.
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func maybeCrouch(_ client: Int) throws(EngineError) {
        guard bots.states[client].timers.attackCrouch < bots.floatTime - 5 else { return }
        let croucher = try boundedCharacteristicFloat(
            bots.states[client].character, .croucher, minimum: 0, maximum: 1)
        if random.fraction() < bots.states[client].thinkTime * croucher {
            bots.states[client].timers.attackCrouch = bots.floatTime + 5 + croucher * 15
        }
    }
}
