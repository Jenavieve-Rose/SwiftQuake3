// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_def.h (`aas_routingcache_t`, `aas_routingupdate_t`, `aas_reversedlink_t`,
// `aas_reachabilityareas_t`, the routing fields of `aas_t`), botlib/be_aas_route.c (its globals),
// botlib/be_aas_routealt.c (its globals)

public import Quake3Foundation

/// The routing state of a loaded map: the tables made once when the map is ready, and the caches of travel times
/// that queries fill (the routing fields of `aas_t`, `be_aas_def.h`).
///
/// id's library kept these in `aasworld` and in globals of `be_aas_route.c` and `be_aas_routealt.c`, and linked
/// its caches with pointers. Here everything is in this one value, owned by ``AASWorld``: the caches live in a pool
/// (``caches``) and refer to each other by index, so no reference outlives what it points at (audit A14.3). The
/// tables are made by ``AASWorld/initializeRouting(engine:)``, thrown away with the whole value on a map change
/// (audit A14.2), and the caches are freed oldest first once they hold more than
/// ``AASRoutingVariables/maximumCacheKilobytes``.
///
/// ```swift
/// let time = world.travelTime(fromArea: area, origin: origin, toArea: goal, flags: .default, engine: engine)
/// print(world.routing.statistics.areaCacheUpdates)
/// ```
public struct AASRouting: Sendable {
    /// The number of travel types, the size of ``travelFlagForType`` (`MAX_TRAVELTYPES`, `aasfile.h`).
    static let travelTypeCount = 32

    /// The most reachabilities of one area that routing uses (the 128 of `AAS_CreateReversedReachability`).
    static let maximumReachabilitiesPerArea = 128

    /// The most areas a reachability's path is traced through (`MAX_REACHABILITYPASSAREAS`).
    static let maximumPassAreas = 32

    /// The flag of each travel type (`travelflagfortype`).
    var travelFlagForType: [AASRouteFlags] = []

    /// The flags of each area's contents (`areacontentstravelflags`).
    var areaContentsTravelFlags: [AASRouteFlags] = []

    /// For each area, the reachabilities that lead into it, in id's order: the last made first
    /// (`reversedreachability`).
    var reversedLinks: [[AASReversedLink]] = []

    /// The travel times inside each area from where each way into it ends to where each way out of it starts,
    /// one row for each reachability (`areatraveltimes`).
    ///
    /// The row of reachability `r`, which leaves area `a`, starts at ``travelTimeRowStart``[`r`] and has one time
    /// for each of ``reversedLinks``[`a`], in that order.
    var areaTravelTimes: [UInt16] = []

    /// Where each reachability's row starts in ``areaTravelTimes``.
    var travelTimeRowStart: [Int] = []

    /// The longest travel time through each portal's area (`portalmaxtraveltimes`).
    var portalMaximumTravelTimes: [Int32] = []

    /// For each reachability, the run of ``reachabilityAreaIndex`` that holds the areas its path passes through
    /// (`reachabilityareas`).
    var reachabilityAreas: [(first: Int, count: Int)] = []

    /// The areas reachabilities pass through (`reachabilityareaindex`).
    var reachabilityAreaIndex: [Int32] = []

    /// Every cache, by index; `nil` for a free place.
    var caches: [AASRoutingCache?] = []

    /// The free places of ``caches``.
    var freeCaches: [Int] = []

    /// For each cluster, for each of its areas, the caches of routes to that area (`clusterareacache`).
    var clusterAreaCaches: [[[Int]]] = []

    /// For each area, the caches of routes from every portal to it (`portalcache`).
    var portalCaches: [[Int]] = []

    /// The cache used least recently (`oldestcache`).
    var oldestCache: Int?

    /// The cache used most recently (`newestcache`).
    var newestCache: Int?

    /// The scratch records of the area routing flood, one for each reachability area of the largest cluster
    /// (`areaupdate`).
    var areaUpdates: [AASRoutingUpdate] = []

    /// The scratch records of the portal routing flood, one for each portal and one for the start
    /// (`portalupdate`).
    var portalUpdates: [AASRoutingUpdate] = []

    /// The scratch records of the hiding flood, one for each area (id's used ``areaUpdates``; see
    /// `Reference/DIFFERENCES.md`).
    var hideUpdates: [AASRoutingUpdate] = []

    /// The best travel time to each area found by the last hiding flood (`hidetraveltimes`).
    var hideTravelTimes: [UInt16] = []

    /// For each area, whether it is a candidate for an alternative route, and its times (`midrangeareas`).
    var midRangeAreas: [AASMidRangeArea] = []

    /// The number of areas whose reachabilities are made, or the number of areas plus 2 once the file's are used
    /// (`numreachabilityareas`).
    var reachabilityAreaCount: Int32 = 0

    /// The counts of the routing work done since the routing was made.
    public internal(set) var statistics = AASRoutingStatistics()

    /// Creates a routing state with nothing made.
    init() {}
}

/// The counts of routing work since the routing was made (`numareacacheupdates`, `numportalcacheupdates`,
/// `routingcachesize`, `be_aas_route.c`).
///
/// ```swift
/// print(world.routing.statistics.cacheBytes)
/// ```
public struct AASRoutingStatistics: Sendable, Equatable {
    /// The number of area caches filled.
    public var areaCacheUpdates: Int32 = 0

    /// The number of portal caches filled.
    public var portalCacheUpdates: Int32 = 0

    /// The size of the caches held, in bytes as id's 32-bit build counted them.
    public var cacheBytes: Int32 = 0

    /// The number of caches filled since the frame started (`frameroutingupdates`).
    public var frameUpdates: Int32 = 0
}

/// A reachability seen from the area it leads into (`aas_reversedlink_t`).
struct AASReversedLink: Sendable, Equatable {
    /// The reachability's number (`linknum`).
    var reachability: Int32

    /// The area it leaves (`areanum`).
    var area: Int32
}

/// The travel times from every area of a cluster to one area, or from every portal to one area (`aas_routingcache_t`).
///
/// A cache is made the first time a route to its area with its travel flags is asked for, and filled by a flood
/// out from the area along the reversed reachabilities. ``travelTimes`` is 0 where the area can't be reached.
struct AASRoutingCache: Sendable {
    /// A Boolean value that indicates whether this is a portal cache rather than an area cache (`type`).
    var isPortal: Bool

    /// When the cache was last used, the library's time in seconds (`time`).
    var time: Float = 0

    /// The cache's size in bytes as id's 32-bit build counted it (`size`).
    var size: Int32

    /// The cluster of the cache (`cluster`).
    var cluster: Int32

    /// The area the routes lead to (`areanum`).
    var area: Int32

    /// The travel time the flood starts with (`starttraveltime`), always 1.
    var startTravelTime: UInt16 = 1

    /// The travel flags the routes may use (`travelflags`).
    var travelFlags: AASRouteFlags

    /// The cache used just before this one (`time_prev`).
    var timePrevious: Int?

    /// The cache used just after this one (`time_next`).
    var timeNext: Int?

    /// The travel time from each of the cluster's reachability areas, or from each portal (`traveltimes`).
    var travelTimes: [UInt16]

    /// For each of the cluster's reachability areas, which of its reachabilities starts the route, counted from
    /// its first (`reachabilities`).
    var reachabilities: [UInt8]

    /// Creates an empty cache.
    ///
    /// - Parameters:
    ///   - isPortal: Whether it is a portal cache.
    ///   - count: The number of travel times it holds.
    ///   - cluster: Its cluster.
    ///   - area: The area the routes lead to.
    ///   - travelFlags: The travel flags the routes may use.
    init(isPortal: Bool, count: Int, cluster: Int32, area: Int32, travelFlags: AASRouteFlags) {
        self.isPortal = isPortal
        // sizeof(aas_routingcache_t) was 64 in id's 32-bit build, then two bytes and one for each area.
        size = Int32(64 + count * 3)
        self.cluster = cluster
        self.area = area
        self.travelFlags = travelFlags
        travelTimes = Array(repeating: 0, count: count)
        reachabilities = Array(repeating: 0, count: count)
    }
}

/// One area or portal waiting in a routing flood (`aas_routingupdate_t`).
struct AASRoutingUpdate: Sendable {
    /// The cluster the update is in, for a portal flood (`cluster`).
    var cluster: Int32 = 0

    /// The area of the update (`areanum`).
    var area: Int32 = 0

    /// Where the area was entered, for the hiding flood (`start`).
    var start = Vector3.zero

    /// The travel time to the area so far (`tmptraveltime`).
    var travelTime: UInt16 = 0

    /// The start in ``AASRouting/areaTravelTimes`` of the row of travel times through the area, or `nil` for the
    /// flood's first area, whose times are all 0 (`areatraveltimes`).
    var travelTimeRow: Int?

    /// A Boolean value that indicates whether the update is waiting in the flood's list (`inlist`).
    var isInList = false

    /// The next update in the list (`next`).
    var next: Int?
}

/// An area's part in the search for alternative routes (`midrangearea_t`, `be_aas_routealt.c`).
struct AASMidRangeArea: Sendable {
    /// A Boolean value that indicates whether the area is a candidate not yet taken into a group (`valid`).
    var isValid = false

    /// The travel time from the start to the area (`starttime`).
    var startTime: UInt16 = 0

    /// The travel time from the area to the goal (`goaltime`).
    var goalTime: UInt16 = 0
}
