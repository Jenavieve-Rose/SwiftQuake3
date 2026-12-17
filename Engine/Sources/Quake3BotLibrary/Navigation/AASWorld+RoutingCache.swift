// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`AAS_UnlinkCache`, `AAS_LinkCache`, `AAS_FreeRoutingCache`,
// `AAS_RemoveRoutingCacheInCluster`, `AAS_RemoveRoutingCacheUsingArea`, `AAS_EnableRoutingArea`,
// `AAS_FreeOldestCache`, `AAS_AllocRoutingCache`, `AAS_GetAreaRoutingCache`, `AAS_GetPortalRoutingCache`)

extension AASWorld {
    /// Returns `true` if routes may pass through an area; changes whether they may when `enable` says so
    /// (`AAS_EnableRoutingArea`).
    ///
    /// Changing an area throws away every cache of its cluster, of both clusters for a portal, and every portal
    /// cache, since their routes may have gone through it.
    ///
    /// ```swift
    /// world.enableRoutingArea(area, enable: 0, engine: engine)  // close it
    /// ```
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - enable: 1 to open the area, 0 to close it, below 0 to only ask.
    ///   - engine: Where an area out of range is printed, with the library's developer messages on.
    /// - Returns: Whether the area was open before the call; `false` for an area out of range.
    @discardableResult
    public mutating func enableRoutingArea(_ area: Int32, enable: Int32, engine: some BotLibraryImport) -> Bool {
        guard area > 0, Int(area) < file.areas.count else {
            if isDeveloper { engine.print(.error, "AAS_EnableRoutingArea: areanum \(area) out of range\n") }
            return false
        }
        let wasDisabled = file.areaSettings[Int(area)].flags.contains(.disabled)
        guard enable >= 0 else { return !wasDisabled }
        if enable != 0 {
            file.areaSettings[Int(area)].flags.remove(.disabled)
        } else {
            file.areaSettings[Int(area)].flags.insert(.disabled)
        }
        if wasDisabled != file.areaSettings[Int(area)].flags.contains(.disabled) {
            removeRoutingCaches(usingArea: area)
        }
        return !wasDisabled
    }

    /// Throws away the caches a change to an area may have made wrong (`AAS_RemoveRoutingCacheUsingArea`).
    ///
    /// id's code read the portal caches even before routing was made, which crashed; here nothing happens then.
    ///
    /// - Parameter area: The area that changed.
    private mutating func removeRoutingCaches(usingArea area: Int32) {
        guard !routing.clusterAreaCaches.isEmpty else { return }
        let cluster = file.areaSettings[Int(area)].cluster
        if cluster > 0 {
            removeRoutingCaches(inCluster: cluster)
        } else {
            let portal = file.portals[Int(-cluster)]
            removeRoutingCaches(inCluster: portal.frontCluster)
            removeRoutingCaches(inCluster: portal.backCluster)
        }
        for area in routing.portalCaches.indices {
            for cache in routing.portalCaches[area] { freeCache(cache) }
            routing.portalCaches[area] = []
        }
    }

    /// Throws away every area cache of a cluster (`AAS_RemoveRoutingCacheInCluster`).
    ///
    /// - Parameter cluster: The cluster.
    private mutating func removeRoutingCaches(inCluster cluster: Int32) {
        for area in routing.clusterAreaCaches[Int(cluster)].indices {
            for cache in routing.clusterAreaCaches[Int(cluster)][area] { freeCache(cache) }
            routing.clusterAreaCaches[Int(cluster)][area] = []
        }
    }

    /// Frees the caches used least recently until they hold no more than ``AASRoutingVariables/maximumCacheKilobytes``
    /// (the loop of `AAS_FreeOldestCache` at the start of `AAS_AreaRouteToGoalArea`).
    ///
    /// id's code freed while the memory zone had less than a megabyte free, which made the caches' bound depend on
    /// everything else in the zone; the port bounds them by `max_routingcache`, which id's code read but never
    /// used (see `Reference/DIFFERENCES.md`). Routes don't depend on which caches are kept: a cache freed is filled
    /// again the same way when next asked for.
    mutating func boundRoutingCaches() {
        let bound = Int64(routingVariables.maximumCacheKilobytes) * 1024
        while Int64(routing.statistics.cacheBytes) > bound, freeOldestCache() {}
    }

    /// Frees the cache used least recently, skipping area caches of routes to a portal (`AAS_FreeOldestCache`).
    ///
    /// - Returns: Whether a cache was freed.
    private mutating func freeOldestCache() -> Bool {
        var candidate = routing.oldestCache
        while let index = candidate, let cache = routing.caches[index] {
            if cache.isPortal || file.areaSettings[Int(cache.area)].cluster >= 0 { break }
            candidate = cache.timeNext
        }
        guard let index = candidate, let cache = routing.caches[index] else { return false }
        if cache.isPortal {
            routing.portalCaches[Int(cache.area)].removeAll { $0 == index }
        } else {
            let number = Int(clusterAreaNumber(inCluster: cache.cluster, area: cache.area))
            routing.clusterAreaCaches[Int(cache.cluster)][number].removeAll { $0 == index }
        }
        freeCache(index)
        return true
    }

    /// Takes a cache out of the list by time, takes its size off the total and frees its place
    /// (`AAS_FreeRoutingCache`).
    ///
    /// - Parameter index: The cache's place in ``AASRouting/caches``.
    private mutating func freeCache(_ index: Int) {
        unlinkCache(index)
        routing.statistics.cacheBytes -= routing.caches[index]?.size ?? 0
        routing.caches[index] = nil
        routing.freeCaches.append(index)
    }

    /// Takes a cache out of the list by time (`AAS_UnlinkCache`).
    ///
    /// - Parameter index: The cache's place in ``AASRouting/caches``.
    private mutating func unlinkCache(_ index: Int) {
        guard let cache = routing.caches[index] else { return }
        if let next = cache.timeNext {
            routing.caches[next]?.timePrevious = cache.timePrevious
        } else {
            routing.newestCache = cache.timePrevious
        }
        if let previous = cache.timePrevious {
            routing.caches[previous]?.timeNext = cache.timeNext
        } else {
            routing.oldestCache = cache.timeNext
        }
        routing.caches[index]?.timePrevious = nil
        routing.caches[index]?.timeNext = nil
    }

    /// Marks a cache, which must not be in the list by time, as used now and puts it last in that list
    /// (`AAS_LinkCache`).
    ///
    /// - Parameter index: The cache's place in ``AASRouting/caches``.
    private mutating func touchCache(_ index: Int) {
        routing.caches[index]?.time = time
        if let newest = routing.newestCache {
            routing.caches[newest]?.timeNext = index
            routing.caches[index]?.timePrevious = newest
        } else {
            routing.oldestCache = index
        }
        routing.newestCache = index
    }

    /// Puts a new cache in a free place and adds its size to the total (`AAS_AllocRoutingCache`).
    ///
    /// - Parameter cache: The cache.
    /// - Returns: Its place in ``AASRouting/caches``.
    private mutating func storeCache(_ cache: AASRoutingCache) -> Int {
        routing.statistics.cacheBytes &+= cache.size
        if let index = routing.freeCaches.popLast() {
            routing.caches[index] = cache
            return index
        }
        routing.caches.append(cache)
        return routing.caches.count - 1
    }

    /// Returns the cache of the travel times from a cluster's areas to one of its areas with some travel flags,
    /// filling it first if there is none (`AAS_GetAreaRoutingCache`).
    ///
    /// - Parameters:
    ///   - cluster: The cluster.
    ///   - area: The area the routes lead to: one of the cluster's, or one of its portals.
    ///   - flags: The travel flags the routes may use.
    /// - Returns: The cache's place in ``AASRouting/caches``.
    mutating func areaRoutingCache(cluster: Int32, area: Int32, flags: AASRouteFlags) -> Int {
        let number = Int(clusterAreaNumber(inCluster: cluster, area: area))
        let found = routing.clusterAreaCaches[Int(cluster)][number].first { routing.caches[$0]?.travelFlags == flags }
        if let found {
            unlinkCache(found)
            touchCache(found)
            return found
        }
        let count = Int(file.clusters[Int(cluster)].reachabilityAreaCount)
        let index = storeCache(
            AASRoutingCache(isPortal: false, count: count, cluster: cluster, area: area, travelFlags: flags))
        routing.clusterAreaCaches[Int(cluster)][number].append(index)
        updateAreaRoutingCache(index)
        touchCache(index)
        return index
    }

    /// Returns the cache of the travel times from every portal to an area with some travel flags, filling it first
    /// if there is none (`AAS_GetPortalRoutingCache`).
    ///
    /// - Parameters:
    ///   - cluster: The area's cluster; the front cluster when the area is a portal.
    ///   - area: The area the routes lead to.
    ///   - flags: The travel flags the routes may use.
    /// - Returns: The cache's place in ``AASRouting/caches``.
    mutating func portalRoutingCache(cluster: Int32, area: Int32, flags: AASRouteFlags) -> Int {
        if let found = routing.portalCaches[Int(area)].first(where: { routing.caches[$0]?.travelFlags == flags }) {
            unlinkCache(found)
            touchCache(found)
            return found
        }
        let index = storeCache(
            AASRoutingCache(isPortal: true, count: file.portals.count, cluster: cluster, area: area, travelFlags: flags)
        )
        routing.portalCaches[Int(area)].append(index)
        updatePortalRoutingCache(index)
        touchCache(index)
        return index
    }

    /// Returns one travel time of a cache.
    ///
    /// - Parameters:
    ///   - cache: The cache's place in ``AASRouting/caches``.
    ///   - slot: The cluster area number or portal number.
    /// - Returns: The time, 0 when the place has no route.
    func cachedTravelTime(_ cache: Int, _ slot: Int) -> UInt16 { routing.caches[cache]?.travelTimes[slot] ?? 0 }

    /// Returns which reachability of its area starts the route cached for one place, counted from the area's first.
    ///
    /// - Parameters:
    ///   - cache: The cache's place in ``AASRouting/caches``.
    ///   - slot: The cluster area number or portal number.
    /// - Returns: The reachability's offset; 0 in a portal cache, which never records them.
    func cachedReachability(_ cache: Int, _ slot: Int) -> Int32 {
        Int32(routing.caches[cache]?.reachabilities[slot] ?? 0)
    }
}
