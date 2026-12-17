// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_dmq3.c (`BotCreateWayPoint`, `BotFindWayPoint`, `BotFreeWaypoints`, `BotInitWaypoints`)

import Quake3BotLibrary
import Quake3Foundation

// MARK: - 14.9b: waypoints

extension NativeGame {
    /// The half size of a waypoint's goal box, in units (`waypointmins` and `waypointmaxs`).
    static let waypointHalfSize: Float = 8

    /// Takes a waypoint from the pool and makes it a point goal (`BotCreateWayPoint`).
    ///
    /// The goal is a 16-unit box around the point in the given area. The name keeps at most 31 bytes, as id's
    /// `Q_strncpyz` into `name[32]` does.
    ///
    /// ```swift
    /// guard let point = try createWaypoint(named: name, origin: goal.origin, area: goal.area) else { break }
    /// ```
    ///
    /// - Parameters:
    ///   - name: The waypoint's name.
    ///   - origin: Where it is, in world units.
    ///   - area: The area it is in.
    /// - Returns: The waypoint, or `nil` after id's "out of waypoints" warning when the pool is empty.
    /// - Throws: `EngineError` when the engine fails.
    mutating func createWaypoint(named name: String, origin: Vector3, area: Int32) throws(EngineError) -> BotWaypoint? {
        guard bots.waypoints.take() else {
            try botPrint(.warning, "BotCreateWayPoint: Out of waypoints\n")
            return nil
        }
        var waypoint = BotWaypoint()
        waypoint.name = String(gameBytes: name.gameBytes.prefix(BotWaypoint.nameCapacity - 1))
        waypoint.goal.origin = origin
        waypoint.goal.mins = Vector3(repeating: -Self.waypointHalfSize)
        waypoint.goal.maxs = Vector3(repeating: Self.waypointHalfSize)
        waypoint.goal.area = area
        return waypoint
    }

    /// Returns the position of the first waypoint in a list with a name (`BotFindWayPoint`).
    ///
    /// - Parameters:
    ///   - name: The name, compared without regard to the case of ASCII letters, as `Q_stricmp` does.
    ///   - waypoints: The list, in id's linked order.
    /// - Returns: The index, or `nil` for none.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    static func waypointIndex(named name: String, in waypoints: [BotWaypoint]) throws(EngineError) -> Int? {
        waypoints.firstIndex { $0.name.matchesIgnoringCase(name) }
    }

    /// Gives a bot's checkpoints and patrol points back to the pool and empties both lists (`BotFreeWaypoints` on
    /// both lists).
    ///
    /// - Parameter client: The bot's client number.
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func freeWaypoints(_ client: Int) throws(EngineError) {
        let team = bots.states[client].team
        bots.waypoints.giveBack(team.checkpoints.count + team.patrolPoints.count)
        bots.states[client].team.checkpoints = []
        bots.states[client].team.patrolPoints = []
        bots.states[client].team.currentPatrolPoint = nil
    }

    /// Puts every waypoint back in the pool (`BotInitWaypoints`).
    ///
    /// - Throws: Nothing; the signature matches the other bot AI calls.
    mutating func initializeWaypoints() throws(EngineError) {
        bots.waypoints.reset()
    }
}
