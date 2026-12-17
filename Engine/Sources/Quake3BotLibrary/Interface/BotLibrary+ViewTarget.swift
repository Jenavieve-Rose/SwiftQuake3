// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_move.c (`BotAddToTarget`, `BotMovementViewTarget`, `BotVisible`,
// `BotPredictVisiblePosition`)

public import Quake3Foundation

extension BotLibrary {
    /// Moves `target` along a leg of the route until the distance walked reaches `maximum`
    /// (`BotAddToTarget`).
    ///
    /// - Parameters:
    ///   - start: The leg's start.
    ///   - end: The leg's end.
    ///   - maximum: The distance to look ahead.
    ///   - distance: The distance walked so far; gains the leg's length, up to `maximum`.
    ///   - target: Becomes `end`, or the point at `maximum` along the leg.
    /// - Returns: `true` if the look-ahead ends on this leg; otherwise, `false`.
    private static func addToTarget(
        from start: Vector3, to end: Vector3, maximum: Float, distance: inout Float, target: inout Vector3
    ) -> Bool {
        var direction = end - start
        let length = direction.normalize()
        if distance + length < maximum {
            target = end
            distance += length
            return false
        }
        target = start + direction * (maximum - distance)
        distance = maximum
        return true
    }

    /// Finds the point a bot looks at while moving: `lookAhead` units along its route to a goal
    /// (`BotMovementViewTarget`).
    ///
    /// The route starts with the bot's last reachability and follows the best reachability from each end. It
    /// stops at a teleporter or weapon jump, and skips over jump pads and movers without counting them. id
    /// writes the target as it goes, so a route that ends early still moves it; `target` keeps that.
    ///
    /// ```swift
    /// var target = Vector3.zero
    /// if library.movementViewTarget(state, goal: goal, travelFlags: .default, lookAhead: 300, target: &target, world: world) {
    ///     aim(at: target)
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - handle: The bot's move state.
    ///   - goal: The goal, or `nil`, which finds nothing.
    ///   - travelFlags: The travel the route may use.
    ///   - lookAhead: How far along the route to look, in units.
    ///   - target: The point; written as id writes it, also when nothing is found.
    ///   - world: The world, for routes and messages.
    /// - Returns: `true` if the look-ahead ended on the route; otherwise, `false`.
    public mutating func movementViewTarget(
        _ handle: Int32, goal: BotGoal?, travelFlags: AASRouteFlags, lookAhead: Float, target: inout Vector3,
        world: some BotLibraryImport
    ) -> Bool {
        guard let state = movement.state(handle, print: world.print), state.lastReachability != 0, let goal else {
            return false
        }
        var number = state.lastReachability
        var end = state.origin
        var lastArea = state.lastArea
        var distance: Float = 0
        while number != 0 && distance < lookAhead {
            let reachability = navigation.reachability(number)
            if Self.addToTarget(
                from: end, to: reachability.start, maximum: lookAhead, distance: &distance, target: &target)
            {
                return true
            }
            switch reachability.travel {
            case .teleport, .rocketJump, .bfgJump: return true
            case .jumpPad, .elevator, .functionBob: break
            default:
                if Self.addToTarget(
                    from: reachability.start, to: reachability.end, maximum: lookAhead, distance: &distance,
                    target: &target)
                {
                    return true
                }
            }
            var unused = BotMoveResultFlags()
            number = reachabilityToGoal(
                from: reachability.end, area: reachability.area, lastGoalArea: state.lastGoalArea,
                lastArea: lastArea, avoiding: state, goal: goal, travelFlags: travelFlags,
                moveTravelFlags: travelFlags, spots: [], flags: &unused, world: world)
            end = reachability.end
            lastArea = reachability.area
            if lastArea == goal.area {
                _ = Self.addToTarget(
                    from: reachability.end, to: goal.origin, maximum: lookAhead, distance: &distance, target: &target)
                return true
            }
        }
        return false
    }

    /// Returns `true` if nothing solid lies between `eye` and `target`; otherwise, `false` (`BotVisible`).
    ///
    /// - Parameters:
    ///   - entity: The entity the trace passes through.
    ///   - eye: Where the line starts.
    ///   - target: Where it ends.
    ///   - world: The world, for the trace.
    /// - Returns: Whether the line is clear of solid and player clip.
    private func isVisible(entity: Int32, eye: Vector3, target: Vector3, world: some BotLibraryImport) -> Bool {
        let mask: Int32 = 1 | 0x10000  // CONTENTS_SOLID | CONTENTS_PLAYERCLIP
        let trace = world.trace(from: eye, mins: .zero, maxs: .zero, to: target, passEntity: entity, contentMask: mask)
        return trace.fraction >= 1
    }

    /// Returns the first point on the route from an area to a goal that the goal can see
    /// (`BotPredictVisiblePosition`).
    ///
    /// The route is followed for at most 20 reachabilities; at each, its start, then its end, is tried, and a
    /// reachability into the goal's area gives its end.
    ///
    /// ```swift
    /// let position = library.predictVisiblePosition(
    ///     origin: enemy.origin, area: enemy.area, goal: goal, travelFlags: .default, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - origin: Where the route starts.
    ///   - area: The area there; 0 finds nothing.
    ///   - goal: The goal, whose entity the visibility traces pass through; `nil` or one with no area finds
    ///     nothing.
    ///   - travelFlags: The travel the route may use.
    ///   - world: The world, for routes and traces.
    /// - Returns: The point, or `nil` when there is none.
    public mutating func predictVisiblePosition(
        origin: Vector3, area: Int32, goal: BotGoal?, travelFlags: AASRouteFlags, world: some BotLibraryImport
    ) -> Vector3? {
        guard let goal, area != 0, goal.area != 0 else { return nil }
        let avoiding = BotMoveState()
        var (current, lastArea, end) = (area, area, origin)
        var hops = 0
        while hops < 20 && current != goal.area {
            var unused = BotMoveResultFlags()
            let number = reachabilityToGoal(
                from: end, area: current, lastGoalArea: goal.area, lastArea: lastArea, avoiding: avoiding, goal: goal,
                travelFlags: travelFlags, moveTravelFlags: travelFlags, spots: [], flags: &unused, world: world)
            guard number != 0 else { return nil }
            let reachability = navigation.reachability(number)
            if isVisible(entity: goal.entity, eye: goal.origin, target: reachability.start, world: world) {
                return reachability.start
            }
            if isVisible(entity: goal.entity, eye: goal.origin, target: reachability.end, world: world) {
                return reachability.end
            }
            if reachability.area == goal.area { return reachability.end }
            lastArea = current
            current = reachability.area
            end = reachability.end
            hops += 1
        }
        return nil
    }
}
