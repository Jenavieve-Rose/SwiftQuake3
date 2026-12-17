// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/be_aas.h (`aas_areainfo_t`, `aas_entityinfo_t`, `aas_trace_t`, `aas_clientmove_t`,
// `aas_altroutegoal_t`, `aas_predictroute_t`)

import Quake3BotLibrary
import Quake3Foundation

extension BotStructureBytes {
    /// Stores an area's information (`aas_areainfo_t`).
    ///
    /// - Parameter information: The information.
    mutating func store(_ information: AASAreaInfo) {
        typealias Layout = BotMemoryLayout.AreaInformation
        set(information.contents.rawValue, at: Layout.contents)
        set(information.flags.rawValue, at: Layout.flags)
        set(information.presence.rawValue, at: Layout.presenceType)
        set(information.cluster, at: Layout.cluster)
        set(information.mins, at: Layout.mins)
        set(information.maxs, at: Layout.maxs)
        set(information.center, at: Layout.center)
    }

    /// Stores an entity's information (`aas_entityinfo_t`).
    ///
    /// - Parameter information: The information.
    mutating func store(_ information: AASEntityInfo) {
        typealias Layout = BotMemoryLayout.EntityInformation
        set(Int32(information.isValid ? 1 : 0), at: Layout.valid)
        set(information.type, at: Layout.type)
        set(information.flags, at: Layout.flags)
        set(information.lastUpdateTime, at: Layout.localTime)
        set(information.updateInterval, at: Layout.updateTime)
        set(information.number, at: Layout.number)
        set(information.origin, at: Layout.origin)
        set(information.angles, at: Layout.angles)
        set(information.oldOrigin, at: Layout.oldOrigin)
        set(information.lastVisibleOrigin, at: Layout.lastVisibleOrigin)
        set(information.mins, at: Layout.mins)
        set(information.maxs, at: Layout.maxs)
        set(information.groundEntity, at: Layout.groundEntity)
        set(information.solid, at: Layout.solid)
        set(information.modelIndex, at: Layout.model)
        set(information.modelIndex2, at: Layout.secondModel)
        set(information.frame, at: Layout.frame)
        set(information.event, at: Layout.event)
        set(information.eventParameter, at: Layout.eventParameter)
        set(information.powerups, at: Layout.powerUps)
        set(information.weapon, at: Layout.weapon)
        set(information.legsAnimation, at: Layout.legsAnimation)
        set(information.torsoAnimation, at: Layout.torsoAnimation)
    }

    /// Stores a client movement prediction (`aas_clientmove_t`), its trace included (`aas_trace_t`).
    ///
    /// - Parameter move: The prediction.
    mutating func store(_ move: AASClientMove) {
        typealias Layout = BotMemoryLayout.ClientMove
        typealias Trace = BotMemoryLayout.AreaTrace
        set(move.endPosition, at: Layout.endPosition)
        set(move.endArea, at: Layout.endArea)
        set(move.velocity, at: Layout.velocity)
        set(Int32(move.trace.startsInSolid ? 1 : 0), at: Layout.trace + Trace.startSolid)
        set(move.trace.fraction, at: Layout.trace + Trace.fraction)
        set(move.trace.endPosition, at: Layout.trace + Trace.endPosition)
        set(move.trace.entity, at: Layout.trace + Trace.entity)
        set(move.trace.lastArea, at: Layout.trace + Trace.lastArea)
        set(move.trace.area, at: Layout.trace + Trace.area)
        set(move.trace.plane, at: Layout.trace + Trace.plane)
        set(move.presence.rawValue, at: Layout.presenceType)
        set(move.stopEvent.rawValue, at: Layout.stopEvent)
        set(move.endContents, at: Layout.endContents)
        set(move.time, at: Layout.time)
        set(move.frames, at: Layout.frames)
    }

    /// Stores a predicted route (`aas_predictroute_t`).
    ///
    /// - Parameter route: The route.
    mutating func store(_ route: AASPredictedRoute) {
        typealias Layout = BotMemoryLayout.PredictedRoute
        set(route.endPosition, at: Layout.endPosition)
        set(route.endArea, at: Layout.endArea)
        set(route.stopEvent.rawValue, at: Layout.stopEvent)
        set(route.endContents.rawValue, at: Layout.endContents)
        set(route.endTravelFlags.rawValue, at: Layout.endTravelFlags)
        set(route.areaCount, at: Layout.areaCount)
        set(route.time, at: Layout.time)
    }

    /// Stores an alternative route goal (`aas_altroutegoal_t`), leaving its padding as it was.
    ///
    /// - Parameters:
    ///   - goal: The goal.
    ///   - base: Where the structure starts in these bytes.
    mutating func store(_ goal: AASAlternativeRouteGoal, at base: Int) {
        typealias Layout = BotMemoryLayout.AlternativeRouteGoal
        set(goal.origin, at: base + Layout.origin)
        set(goal.area, at: base + Layout.area)
        for (offset, time) in [
            (Layout.startTravelTime, goal.startTravelTime), (Layout.goalTravelTime, goal.goalTravelTime),
            (Layout.extraTravelTime, goal.extraTravelTime),
        ] {
            bytes[base + offset] = UInt8(truncatingIfNeeded: time)
            bytes[base + offset + 1] = UInt8(truncatingIfNeeded: time >> 8)
        }
    }
}
