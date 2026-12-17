// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`max_routingcache`), botlib/be_aas_reach.c (`forcereachability`,
// `grapplereach`, `bot_visualizejumppads`), botlib/be_aas_cluster.c (`forceclustering`), botlib/be_aas_main.c
// (`forcewrite`, `aasoptimize`)

/// The library variables routing and the forced computations read (`max_routingcache`, `forcereachability`,
/// `forceclustering`, `forcewrite`, `aasoptimize`, `grapplereach`, `bot_visualizejumppads`).
///
/// id's library read them from its variables as it went; the port's ``AASWorld`` is given them by the library
/// before it loads a map and starts frames.
///
/// ```swift
/// world.routingVariables = AASRoutingVariables(maximumCacheKilobytes: 4096)
/// ```
public struct AASRoutingVariables: Sendable, Equatable {
    /// The most memory the routing caches may hold, in kilobytes counted as id's 32-bit build counted them
    /// (`max_routingcache`, default 4096).
    public var maximumCacheKilobytes: Int32

    /// A Boolean value that indicates whether the reachabilities are made again even when the file has them
    /// (`forcereachability`).
    public var forceReachability: Bool

    /// A Boolean value that indicates whether the clusters are made again even when the file has them
    /// (`forceclustering`).
    public var forceClustering: Bool

    /// A Boolean value that indicates whether the map's file is written once it is ready even when nothing in it
    /// was made again (`forcewrite`).
    public var forceWrite = false

    /// A Boolean value that indicates whether a file written is optimised first (`aasoptimize`, default 0).
    public var optimize = false

    /// A Boolean value that indicates whether reachabilities made again include grapple hook ones
    /// (`grapplereach`).
    public var grappleReachability = false

    /// A Boolean value that indicates whether jump pad predictions print what they would draw
    /// (`bot_visualizejumppads`, default 0).
    public var visualizeJumpPads = false

    /// Creates the variables.
    ///
    /// The variables only this initializer's parameters don't name start off.
    ///
    /// - Parameters:
    ///   - maximumCacheKilobytes: The most memory the routing caches may hold, in kilobytes.
    ///   - forceReachability: Whether the reachabilities are made again.
    ///   - forceClustering: Whether the clusters are made again.
    public init(maximumCacheKilobytes: Int32 = 4096, forceReachability: Bool = false, forceClustering: Bool = false) {
        self.maximumCacheKilobytes = maximumCacheKilobytes
        self.forceReachability = forceReachability
        self.forceClustering = forceClustering
    }

    /// Creates the variables from the library's, as id's code read them.
    ///
    /// `max_routingcache` is made with its default of 4096 when it is missing, as `LibVarValue` in
    /// `AAS_InitRouting` (`be_aas_route.c`) makes it; `forcereachability` and `forceclustering` are only read, as
    /// `LibVarGetValue` in `AAS_InitReachability` (`be_aas_reach.c`) and `AAS_InitClustering` (`be_aas_cluster.c`)
    /// reads them, and count when their value truncated to a whole number is not 0. `forcewrite`, `grapplereach`,
    /// `aasoptimize` and `bot_visualizejumppads` are read here too, when the map loads, where id's library read
    /// them as the computations reached them; `aasoptimize` and `bot_visualizejumppads` are made with their
    /// defaults when missing, as `LibVarValue` made them.
    ///
    /// ```swift
    /// world.routingVariables = AASRoutingVariables(variables: &variables)
    /// ```
    ///
    /// - Parameter variables: The library's variables, which gain `max_routingcache` if it was missing.
    public init(variables: inout LibraryVariables) {
        maximumCacheKilobytes = AASWorld.truncatedInt32(variables.value("max_routingcache", default: "4096"))
        forceReachability = AASWorld.truncatedInt32(variables.value(of: "forcereachability")) != 0
        forceClustering = AASWorld.truncatedInt32(variables.value(of: "forceclustering")) != 0
        forceWrite = AASWorld.truncatedInt32(variables.value(of: "forcewrite")) != 0
        optimize = AASWorld.truncatedInt32(variables.value("aasoptimize", default: "0")) != 0
        grappleReachability = AASWorld.truncatedInt32(variables.value(of: "grapplereach")) != 0
        visualizeJumpPads = AASWorld.truncatedInt32(variables.value("bot_visualizejumppads", default: "0")) != 0
    }
}
