// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_AAS_*`), server/sv_game.c

/// The bot library's area awareness calls from the game module: areas, map entities, routes and movement
/// prediction (`BOTLIB_AAS_*`, `g_public.h`).
///
/// The raw value is the system call's number. The area awareness system comes with chunks 14.2 to 14.5; ``chunk``
/// names the one each call waits for, and the bridge's drop names it. ``isInitialized`` is answered now: no map's
/// areas are loaded until then.
///
/// ```swift
/// BotNavigationCall.travelTime.chunk  // "14.4"
/// ```
enum BotNavigationCall: Int32, CaseIterable, Sendable {
    /// Lets routes through an area or not (`BOTLIB_AAS_ENABLE_ROUTING_AREA`): the area and the switch.
    case enableRoutingArea = 300

    /// Lists the areas a box touches (`BOTLIB_AAS_BBOX_AREAS`): the corners, the list and its size.
    case boxAreas = 301

    /// Describes an area (`BOTLIB_AAS_AREA_INFO`): the area and the `aas_areainfo_t`.
    case areaInformation = 302

    /// Describes an entity as the library last saw it (`BOTLIB_AAS_ENTITY_INFO`): the number and the
    /// `aas_entityinfo_t`.
    case entityInformation = 303

    /// Gives whether a map's areas are loaded (`BOTLIB_AAS_INITIALIZED`).
    case isInitialized = 304

    /// Gives the box of a way of standing (`BOTLIB_AAS_PRESENCE_TYPE_BOUNDING_BOX`): the presence type and the corners.
    case presenceBox = 305

    /// Gives the library's time in seconds (`BOTLIB_AAS_TIME`).
    case time = 306

    /// Gives the area a point is in (`BOTLIB_AAS_POINT_AREA_NUM`): the point.
    case pointArea = 307

    /// Lists the areas along a line (`BOTLIB_AAS_TRACE_AREAS`): the ends, the areas, the points and the size.
    case traceAreas = 308

    /// Gives what fills a point, as the areas know it (`BOTLIB_AAS_POINT_CONTENTS`): the point.
    case pointContents = 309

    /// Gives the map entity after one (`BOTLIB_AAS_NEXT_BSP_ENTITY`): the entity.
    case nextMapEntity = 310

    /// Reads a map entity's key as text (`BOTLIB_AAS_VALUE_FOR_BSP_EPAIR_KEY`): the entity, the key, the buffer and its
    /// size.
    case mapEntityText = 311

    /// Reads a map entity's key as a vector (`BOTLIB_AAS_VECTOR_FOR_BSP_EPAIR_KEY`): the entity, the key and the
    /// vector.
    case mapEntityVector = 312

    /// Reads a map entity's key as a number (`BOTLIB_AAS_FLOAT_FOR_BSP_EPAIR_KEY`): the entity, the key and the number.
    case mapEntityFloat = 313

    /// Reads a map entity's key as a whole number (`BOTLIB_AAS_INT_FOR_BSP_EPAIR_KEY`): the entity, the key and the
    /// number.
    case mapEntityInteger = 314

    /// Gives whether an area can be reached (`BOTLIB_AAS_AREA_REACHABILITY`): the area.
    case areaReachability = 315

    /// Gives the time from an area to a goal's (`BOTLIB_AAS_AREA_TRAVEL_TIME_TO_GOAL_AREA`): the area, the origin, the
    /// goal's area and the travel flags.
    case travelTime = 316

    /// Gives whether a point is in water (`BOTLIB_AAS_SWIMMING`): the point.
    case isSwimming = 317

    /// Predicts a player's movement (`BOTLIB_AAS_PREDICT_CLIENT_MOVEMENT`): the `aas_clientmove_t` and the twelve
    /// inputs of `AAS_PredictClientMovement`.
    case predictClientMovement = 318

    /// Lists other ways to a goal (`BOTLIB_AAS_ALTERNATIVE_ROUTE_GOAL`): the start, its area, the goal, its area, the
    /// travel flags, the list, its size and the kind.
    case alternativeRouteGoals = 575

    /// Follows a route ahead (`BOTLIB_AAS_PREDICT_ROUTE`): the `aas_predictroute_t` and the ten inputs of
    /// `AAS_PredictRoute`.
    case predictRoute = 576

    /// Gives the routing index of the area a point is in (`BOTLIB_AAS_POINT_REACHABILITY_AREA_INDEX`): the point.
    case pointReachabilityAreaIndex = 577

    /// The kinds of the call's argument words in order, as `SV_GameSystemCalls` (`sv_game.c`) reads them: `i` for
    /// `args[n]`, `f` for `VMF(n)` and `a` for `VMA(n)`.
    var signature: String {
        switch self {
        case .isInitialized, .time: ""
        case .pointArea, .pointContents, .isSwimming, .pointReachabilityAreaIndex: "a"
        case .traceAreas: "aaaai"
        case .boxAreas: "aaai"
        case .predictClientMovement: "aiaiiaaiifiii"
        case .alternativeRouteGoals: "aiaiiaii"
        case .predictRoute: "aiaiiiiiiii"
        case .nextMapEntity, .areaReachability: "i"
        case .areaInformation, .entityInformation: "ia"
        case .presenceBox, .mapEntityVector, .mapEntityFloat, .mapEntityInteger: "iaa"
        case .mapEntityText: "iaai"
        case .travelTime: "iaii"
        case .enableRoutingArea: "ii"
        }
    }

    /// The design doc's chunk that ports the library code this call reaches.
    var chunk: String {
        switch self {
        case .isInitialized, .time: "14.2"
        case .boxAreas, .areaInformation, .entityInformation, .presenceBox, .pointArea, .traceAreas, .pointContents,
            .nextMapEntity, .mapEntityText, .mapEntityVector, .mapEntityFloat, .mapEntityInteger:
            "14.3"
        case .enableRoutingArea, .areaReachability, .travelTime, .alternativeRouteGoals, .predictRoute,
            .pointReachabilityAreaIndex:
            "14.4"
        case .isSwimming, .predictClientMovement: "14.5"
        }
    }
}
