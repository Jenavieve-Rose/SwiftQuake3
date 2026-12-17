// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`BotChooseLTGItem`, `BotChooseNBGItem`, `BotTouchingGoal`,
// `BotItemGoalInVisButNotVisible`, `TRAVELTIME_SCALE`, `AVOID_DROPPED_TIME`, `DROPPEDWEIGHT`)

public import Quake3Foundation

extension BotLibrary {
    /// Chooses the level item worth most for its travel time and pushes it as a long-term goal
    /// (`BotChooseLTGItem`).
    ///
    /// Each item in play with an area and an entity (or a roam point) weighs its item weight, drawn within its
    /// balance range (`FuzzyWeightUndecided`, as id built the file with `UNDECIDEDFUZZY`), plus the
    /// `droppedweight` variable when dropped, times its weight when a roam point; it is divided by the travel
    /// time in seconds unless the bot still avoids it for longer than 90% of that time. The best item is pushed
    /// and avoided for its respawn time (10 seconds when dropped).
    ///
    /// ```swift
    /// let chosen = library.chooseLongTermGoal(state, origin: origin, inventory: inventory, travelFlags: flags,
    ///     world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's goal state.
    ///   - origin: The bot's origin.
    ///   - inventory: The bot's inventory.
    ///   - travelFlags: The ways the bot may travel.
    ///   - world: The world, for routes and messages.
    /// - Returns: `true` if a goal was pushed; otherwise, `false`.
    public mutating func chooseLongTermGoal(
        _ handle: Int32, origin: Vector3, inventory: [Int32], travelFlags: AASRouteFlags, world: some BotLibraryImport
    ) -> Bool {
        chooseItemGoal(
            handle, origin: origin, inventory: inventory, travelFlags: travelFlags, nearby: nil, world: world)
    }

    /// Chooses a level item near the bot worth a detour from its long-term goal and pushes it
    /// (`BotChooseNBGItem`).
    ///
    /// As ``chooseLongTermGoal(_:origin:inventory:travelFlags:world:)``, but only items reached in less than
    /// `maximumTime`, and, with a long-term goal, only items from which that goal is no farther than from the bot
    /// (a dropped item always qualifies).
    ///
    /// - Parameters:
    ///   - handle: The bot's goal state.
    ///   - origin: The bot's origin.
    ///   - inventory: The bot's inventory.
    ///   - travelFlags: The ways the bot may travel.
    ///   - longTermGoal: The bot's long-term goal, or `nil`.
    ///   - maximumTime: The longest travel time to the item, in hundredths of a second.
    ///   - world: The world, for routes and messages.
    /// - Returns: `true` if a goal was pushed; otherwise, `false`.
    public mutating func chooseNearbyGoal(
        _ handle: Int32, origin: Vector3, inventory: [Int32], travelFlags: AASRouteFlags, longTermGoal: BotGoal?,
        maximumTime: Float, world: some BotLibraryImport
    ) -> Bool {
        chooseItemGoal(
            handle, origin: origin, inventory: inventory, travelFlags: travelFlags,
            nearby: (longTermGoal, maximumTime), world: world)
    }

    /// Chooses and pushes an item goal, for a long-term goal or, with `nearby`, a nearby one.
    ///
    /// - Parameters:
    ///   - handle: The bot's goal state.
    ///   - origin: The bot's origin.
    ///   - inventory: The bot's inventory.
    ///   - travelFlags: The ways the bot may travel.
    ///   - nearby: The long-term goal and the longest travel time, for a nearby goal; `nil` for a long-term one.
    ///   - world: The world, for routes and messages.
    /// - Returns: `true` if a goal was pushed; otherwise, `false`.
    private mutating func chooseItemGoal(
        _ handle: Int32, origin: Vector3, inventory: [Int32], travelFlags: AASRouteFlags,
        nearby: (goal: BotGoal?, maximumTime: Float)?, world: some BotLibraryImport
    ) -> Bool {
        guard let state = goals.state(handle, print: world.print), let weightHandle = state.weights else {
            return false
        }
        var area = reachabilityArea(at: origin, client: state.client, world: world)
        if area == 0 || navigation.reachabilityCount(ofArea: area, engine: world) == 0 {
            area = state.lastReachabilityArea
        }
        goals.states[Int(handle)]?.lastReachabilityArea = area
        guard area != 0 else { return false }
        var longTermTime: Int32 = 99_999
        if let nearby, let goal = nearby.goal {
            longTermTime = navigation.travelTime(
                fromArea: area, origin: origin, toArea: goal.area, flags: travelFlags, engine: world)
        }
        guard let items = goals.items?.items else { return false }
        let configuration = weights[weightHandle]
        var best: (weight: Float, item: LevelItem?) = (0, nil)
        for item in goals.levelItems where goals.isInPlay(item) {
            guard item.goalArea != 0, item.entity != 0 || item.flags.contains(.roam) else { continue }
            let info = items[Int(item.itemInfo)]
            let weightNumber = state.weightIndex[Int(info.number)]
            guard weightNumber >= 0 else { continue }
            // be_ai_goal.c is built with UNDECIDEDFUZZY: each weight is drawn within its balance range.
            var weight = configuration.undecidedWeight(Int(weightNumber), inventory: inventory, random: &random)
            if item.timeout != 0 { weight += variables.value(of: "droppedweight") }
            if item.flags.contains(.roam) { weight *= item.weight }
            guard weight > 0 else { continue }
            let time = navigation.travelTime(
                fromArea: area, origin: origin, toArea: item.goalArea, flags: travelFlags, engine: world)
            guard time > 0, nearby.map({ Float(time) < $0.maximumTime }) ?? true else { continue }
            let avoid = avoidGoalTime(handle, number: item.number, world: world)
            if Double(avoid) - Double(time) * 0.009 > 0 { continue }
            weight = Float(Double(weight) / (Double(Float(time)) * 0.01))
            guard weight > best.weight else { continue }
            if let nearby {
                var itemTime: Int32 = 0
                if let goal = nearby.goal, item.timeout == 0 {
                    itemTime = navigation.travelTime(
                        fromArea: item.goalArea, origin: item.goalOrigin, toArea: goal.area, flags: travelFlags,
                        engine: world)
                }
                guard itemTime <= longTermTime else { continue }
            }
            best = (weight, item)
        }
        guard let chosen = best.item else { return false }
        let info = items[Int(chosen.itemInfo)]
        var goal = BotGoal()
        goal.origin = chosen.goalOrigin
        goal.mins = info.mins
        goal.maxs = info.maxs
        goal.area = chosen.goalArea
        goal.entity = chosen.entity
        goal.number = chosen.number
        goal.flags = .item
        if chosen.timeout != 0 { goal.flags.insert(.dropped) }
        if chosen.flags.contains(.roam) { goal.flags.insert(.roam) }
        goal.itemInfo = chosen.itemInfo
        addToAvoidGoals(handle, number: chosen.number, time: chosen.timeout != 0 ? 10 : Self.avoidTime(respawn: info))
        pushGoal(handle, goal, world: world)
        return true
    }

    /// Returns `true` if a point is inside a goal's box grown by a standing player's box; otherwise, `false`
    /// (`BotTouchingGoal`).
    ///
    /// - Parameters:
    ///   - origin: The bot's origin.
    ///   - goal: The goal.
    ///   - world: The world, for messages.
    /// - Returns: Whether the bot touches the goal.
    public func isTouchingGoal(_ origin: Vector3, _ goal: BotGoal, world: some BotLibraryImport) -> Bool {
        let box = navigation.presenceBoundingBox(.normal, engine: world)
        let lower = goal.mins - box.maxs + goal.origin
        let upper = goal.maxs - box.mins + goal.origin
        return (0..<3).allSatisfy { origin[$0] >= lower[$0] && origin[$0] <= upper[$0] }
    }

    /// Returns `true` if an item goal's place is in sight but its entity hasn't been seen for half a second, so
    /// someone took it; otherwise, `false` (`BotItemGoalInVisButNotVisible`).
    ///
    /// id aimed at the goal's origin plus its `mins` (it added `mins` to itself instead of `maxs` before
    /// halving); that is kept.
    ///
    /// - Parameters:
    ///   - viewer: The bot's entity, which the trace ignores.
    ///   - eye: The bot's eye.
    ///   - goal: The goal.
    ///   - world: The world, for traces and entities.
    /// - Returns: Whether the item is gone.
    public func isItemGoalHidden(_ viewer: Int32, eye: Vector3, goal: BotGoal, world: some BotLibraryImport) -> Bool {
        guard goal.flags.contains(.item) else { return false }
        let middle = goal.origin + (goal.mins + goal.mins) * 0.5
        let trace = world.trace(from: eye, mins: .zero, maxs: .zero, to: middle, passEntity: viewer, contentMask: 1)
        guard trace.fraction >= 1, goal.entity > 0 else { return false }
        let info = navigation.entityInfo(goal.entity, engine: world)
        return Double(info.lastUpdateTime) < Double(navigation.time) - 0.5
    }
}
