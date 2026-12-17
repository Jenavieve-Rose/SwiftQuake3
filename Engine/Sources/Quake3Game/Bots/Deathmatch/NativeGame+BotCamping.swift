// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotGoCamp`, `BotWantsToCamp`, `BotDontAvoid`, `BotGoForPowerups`, `BotRoamGoal`)

import Quake3Assets
import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: camping, powerups and roaming

extension NativeGame {
    /// The long-term goals during which a bot doesn't decide to camp (`BotWantsToCamp`).
    static let goalsWithoutCamping: [LongTermGoal] = [
        .teamHelp, .teamAccompany, .defendKeyArea, .getFlag, .rushBase, .camp, .campOrder, .patrol,
    ]

    /// The powerups a bot stops avoiding when it goes for powerups, in id's order (`BotGoForPowerups`).
    static let powerupItemNames = ["Quad Damage", "Regeneration", "Battle Suit", "Speed", "Invisibility"]

    /// The farthest camp spot a bot goes to, in the routing's hundredths of a second.
    static let farthestCampSpot: Int32 = 150

    /// Sends a bot to camp at a goal (`BotGoCamp`).
    ///
    /// A bot camps for 2 to 5 minutes and a few seconds more, by its camper characteristic; a born camper
    /// (above 0.99) camps for good. The bot says nothing when it arrives.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - goal: Where to camp.
    /// - Throws: `EngineError` when the library fails.
    mutating func goCamp(_ client: Int, goal: BotGoal) throws(EngineError) {
        bots.states[client].team.decisionMaker = client
        bots.states[client].team.messageTime = 0
        bots.states[client].team.longTermGoal = .camp
        bots.states[client].team.goal = goal
        let camper = try boundedCharacteristicFloat(bots.states[client].character, .camper, minimum: 0, maximum: 1)
        if camper > 0.99 {
            bots.states[client].team.goalTime = bots.floatTime + 99999
        } else {
            bots.states[client].team.goalTime = bots.floatTime + 120 + 180 * camper + random.fraction() * 15
        }
        bots.states[client].timers.camp = bots.floatTime
        bots.states[client].team.teammate = 0
        bots.states[client].timers.arrive = 1
    }

    /// Returns `true` if a bot decides to camp, and sends it to the nearest camp spot; otherwise, `false`
    /// (`BotWantsToCamp`).
    ///
    /// A bot camps only when its camper characteristic is at least 0.1, it has no team goal, it hasn't camped
    /// recently, a draw falls within its camper characteristic, it has the aggression, it has a weapon fit for
    /// camping, and a camp spot is within 1.5 seconds. A failed draw counts as camping, so the bot waits again.
    ///
    /// id's test of the rocket launcher reads `inventory[INVENTORY_ROCKETS < 10]`, which is slot 0, never filled;
    /// the port reads the same slot.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: `true` if the bot goes to camp; otherwise, `false`.
    /// - Throws: `EngineError` when the library fails.
    mutating func wantsToCamp(_ client: Int) throws(EngineError) -> Bool {
        let camper = try boundedCharacteristicFloat(bots.states[client].character, .camper, minimum: 0, maximum: 1)
        if camper < 0.1 { return false }
        if let goal = bots.states[client].team.longTermGoal, Self.goalsWithoutCamping.contains(goal) { return false }
        if bots.states[client].timers.camp > bots.floatTime - 60 + 300 * (1 - camper) { return false }
        if random.fraction() > camper {
            bots.states[client].timers.camp = bots.floatTime
            return false
        }
        if try aggression(client) < 50 { return false }
        let inventory = bots.states[client].inventory
        let hasRockets = inventory[BotInventory.rocketLauncher] > 0 && inventory[0] == 0
        let hasSlugs = inventory[BotInventory.railgun] > 0 && inventory[BotInventory.slugs] >= 10
        let hasBFG = inventory[BotInventory.bfg] > 0 && inventory[BotInventory.bfgAmmunition] >= 10
        if !hasRockets && !hasSlugs && !hasBFG { return false }
        guard let best = try nearestCampSpot(client), best.time <= Self.farthestCampSpot else { return false }
        try goCamp(client, goal: best.goal)
        bots.states[client].team.isOrdered = false
        return true
    }

    /// Returns the camp spot a bot reaches soonest, and how long it takes.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The spot and its travel time, or `nil` when no spot can be reached.
    /// - Throws: `EngineError` when the library fails.
    private mutating func nearestCampSpot(_ client: Int) throws(EngineError) -> (goal: BotGoal, time: Int32)? {
        var best: (goal: BotGoal, time: Int32)?
        var spot = try nextCampSpotGoal(after: 0)
        while let found = spot {
            let state = bots.states[client]
            let time = try areaTravelTime(
                from: state.area, origin: state.origin, to: found.goal.area,
                travelFlags: AASRouteFlags.default.rawValue)
            if time != 0, time < best?.time ?? 99999 { best = (found.goal, time) }
            spot = try nextCampSpotGoal(after: found.number)
        }
        return best
    }

    /// Takes every item with a name off a bot's list of goals to avoid (`BotDontAvoid`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - itemName: The item's name, such as `Quad Damage`.
    /// - Throws: `EngineError` when the library fails.
    mutating func dontAvoid(_ client: Int, itemName: String) throws(EngineError) {
        var item = try levelItemGoal(after: -1, classname: itemName)
        while let found = item {
            try removeFromBotAvoidGoals(bots.states[client].goalState, number: found.goal.number)
            item = try levelItemGoal(after: found.index, classname: itemName)
        }
    }

    /// Makes a bot go for the powerups again: none is avoided, and the bot picks a new long-term goal
    /// (`BotGoForPowerups`).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: `EngineError` when the library fails.
    mutating func goForPowerups(_ client: Int) throws(EngineError) {
        for name in Self.powerupItemNames { try dontAvoid(client, itemName: name) }
        bots.states[client].timers.longTermGoal = 0
    }

    /// Returns a random place to roam to, on a floor without lava or slime where it can (`BotRoamGoal`).
    ///
    /// Up to ten times a point 100 to 900 units away across and up to 96 up or down is drawn; the line to it is
    /// traced, and a point 40 units short of where the line stops, more than 200 units away, is kept when the
    /// floor below it is no lava or slime. Otherwise the last point drawn is used.
    ///
    /// - Parameter client: The bot's client number.
    /// - Returns: The place, in world units.
    /// - Throws: `EngineError` when the engine fails.
    mutating func roamGoal(_ client: Int) throws(EngineError) -> Vector3 {
        let origin = bots.states[client].origin
        let entity = bots.states[client].entity
        let solid = Int32(bitPattern: ContentFlags.solid.rawValue)
        var best = origin
        for _ in 0..<10 {
            best = origin
            let draw = random.fraction()
            if draw > 0.25 {
                if random.fraction() < 0.5 {
                    best.x -= 800 * random.fraction() + 100
                } else {
                    best.x += 800 * random.fraction() + 100
                }
            }
            if draw < 0.75 {
                if random.fraction() < 0.5 {
                    best.y -= 800 * random.fraction() + 100
                } else {
                    best.y += 800 * random.fraction() + 100
                }
            }
            best.z += 96 * random.signedFraction()
            var trace = try botTrace(
                from: origin, minimums: .zero, maximums: .zero, to: best, passing: entity, mask: solid)
            var direction = trace.endPosition - origin
            let length = direction.normalize()
            guard length > 200 else { continue }
            best = origin + direction * (length * trace.fraction - 40)
            let below = Vector3(best.x, best.y, best.z - 800)
            trace = try botTrace(from: best, minimums: .zero, maximums: .zero, to: below, passing: entity, mask: solid)
            guard !trace.startSolid else { continue }
            var floor = trace.endPosition
            floor.z += 1
            let contents = try services.contents(at: floor, passing: Int32(entity), in: &self)
            if contents.isDisjoint(with: [.lava, .slime]) { return best }
        }
        return best
    }
}
