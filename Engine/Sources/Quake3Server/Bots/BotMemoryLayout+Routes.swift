// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: the headers each structure names; offsets from `Reference/botlayouts.py`

extension BotMemoryLayout {
    /// A trace through the areas, inside `aas_clientmove_t` (`aas_trace_t`, `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.AreaTrace.startSolid)
    /// ```
    enum AreaTrace {
        /// The structure's size in bytes.
        static let size = 36

        /// The offset of `startsolid`: whether it started in a solid area, an integer.
        static let startSolid = 0

        /// The offset of `fraction`: how far it got, a float.
        static let fraction = 4

        /// The offset of `endpos`: where it ended, three floats.
        static let endPosition = 8

        /// The offset of `ent`: the entity it hit, an integer.
        static let entity = 20

        /// The offset of `lastarea`: the last area it was in, an integer.
        static let lastArea = 24

        /// The offset of `area`: the area it hit, an integer.
        static let area = 28

        /// The offset of `planenum`: the plane it hit, an integer.
        static let plane = 32
    }

    /// A movement prediction's result, which `BOTLIB_AAS_PREDICT_CLIENT_MOVEMENT` writes (`aas_clientmove_t`,
    /// `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.ClientMove.endPosition)
    /// ```
    enum ClientMove {
        /// The structure's size in bytes.
        static let size = 84

        /// The offset of `endpos`: where the prediction ended, three floats.
        static let endPosition = 0

        /// The offset of `endarea`: the area it ended in, an integer.
        static let endArea = 12

        /// The offset of `velocity`: the velocity at the end, three floats.
        static let velocity = 16

        /// The offset of `trace`: the last trace, a ``BotMemoryLayout/AreaTrace``.
        static let trace = 28

        /// The offset of `presencetype`: the way of standing at the end, an integer.
        static let presenceType = 64

        /// The offset of `stopevent`: the `SE_*` event that stopped it, an integer.
        static let stopEvent = 68

        /// The offset of `endcontents`: the contents at the end, an integer.
        static let endContents = 72

        /// The offset of `time`: the seconds predicted, a float.
        static let time = 76

        /// The offset of `frames`: the frames predicted, an integer.
        static let frames = 80
    }

    /// Another way to a goal, which `BOTLIB_AAS_ALTERNATIVE_ROUTE_GOAL` writes (`aas_altroutegoal_t`, `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.AlternativeRouteGoal.origin)
    /// ```
    enum AlternativeRouteGoal {
        /// The structure's size in bytes.
        static let size = 24

        /// The offset of `origin`: where the way goes through, three floats.
        static let origin = 0

        /// The offset of `areanum`: its area, an integer.
        static let area = 12

        /// The offset of `starttraveltime`: the time from the start, an unsigned 16-bit number.
        static let startTravelTime = 16

        /// The offset of `goaltraveltime`: the time to the goal, an unsigned 16-bit number.
        static let goalTravelTime = 18

        /// The offset of `extratraveltime`: the time it adds to the shortest way, an unsigned 16-bit number.
        static let extraTravelTime = 20
    }

    /// A route prediction's result, which `BOTLIB_AAS_PREDICT_ROUTE` writes (`aas_predictroute_t`, `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.PredictedRoute.endPosition)
    /// ```
    enum PredictedRoute {
        /// The structure's size in bytes.
        static let size = 36

        /// The offset of `endpos`: where the prediction ended, three floats.
        static let endPosition = 0

        /// The offset of `endarea`: the area it ended in, an integer.
        static let endArea = 12

        /// The offset of `stopevent`: the `RSE_*` event that stopped it, an integer.
        static let stopEvent = 16

        /// The offset of `endcontents`: the contents at the end, an integer.
        static let endContents = 20

        /// The offset of `endtravelflags`: the travel flags at the end, an integer.
        static let endTravelFlags = 24

        /// The offset of `numareas`: the areas predicted, an integer.
        static let areaCount = 28

        /// The offset of `time`: the hundredths of a second predicted, an integer.
        static let time = 32
    }

    /// A goal, which the goal and movement calls read and write (`bot_goal_t`, `be_ai_goal.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.Goal.origin)
    /// ```
    enum Goal {
        /// The structure's size in bytes.
        static let size = 56

        /// The offset of `origin`: where the goal is, three floats.
        static let origin = 0

        /// The offset of `areanum`: its area, an integer.
        static let area = 12

        /// The offset of `mins`: its box's lowest corner, three floats.
        static let mins = 16

        /// The offset of `maxs`: its box's highest corner, three floats.
        static let maxs = 28

        /// The offset of `entitynum`: its entity, an integer.
        static let entity = 40

        /// The offset of `number`: its number, an integer.
        static let number = 44

        /// The offset of `flags`: its flags, an integer.
        static let flags = 48

        /// The offset of `iteminfo`: its item's information, an integer.
        static let item = 52
    }

    /// A move state's start, which `BOTLIB_AI_INIT_MOVE_STATE` reads (`bot_initmove_t`, `be_ai_move.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.InitialMove.origin)
    /// ```
    enum InitialMove {
        /// The structure's size in bytes.
        static let size = 68

        /// The offset of `origin`: where the bot is, three floats.
        static let origin = 0

        /// The offset of `velocity`: its velocity, three floats.
        static let velocity = 12

        /// The offset of `viewoffset`: its eyes' height, three floats.
        static let viewOffset = 24

        /// The offset of `entitynum`: its entity, an integer.
        static let entity = 36

        /// The offset of `client`: its client, an integer.
        static let client = 40

        /// The offset of `thinktime`: the seconds it thinks for, a float.
        static let thinkTime = 44

        /// The offset of `presencetype`: its way of standing, an integer.
        static let presenceType = 48

        /// The offset of `viewangles`: its view angles, three floats.
        static let viewAngles = 52

        /// The offset of `or_moveflags`: flags added to its movement flags, an integer.
        static let moveFlags = 64
    }

    /// A move's result, which the movement calls write (`bot_moveresult_t`, `be_ai_move.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.MoveResult.failure)
    /// ```
    enum MoveResult {
        /// The structure's size in bytes.
        static let size = 52

        /// The offset of `failure`: whether the move failed, an integer.
        static let failure = 0

        /// The offset of `type`: why it failed or was blocked, an integer.
        static let type = 4

        /// The offset of `blocked`: whether an entity blocked it, an integer.
        static let blocked = 8

        /// The offset of `blockentity`: the entity that blocked it, an integer.
        static let blockingEntity = 12

        /// The offset of `traveltype`: the last travel type used, an integer.
        static let travelType = 16

        /// The offset of `flags`: the result's flags, an integer.
        static let flags = 20

        /// The offset of `weapon`: the weapon the move needs, an integer.
        static let weapon = 24

        /// The offset of `movedir`: the direction moved, three floats.
        static let moveDirection = 28

        /// The offset of `ideal_viewangles`: the angles to look along for the move, three floats.
        static let idealViewAngles = 40
    }
}
