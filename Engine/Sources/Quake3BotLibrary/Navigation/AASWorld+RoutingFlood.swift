// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_route.c (`AAS_UpdateAreaRoutingCache`, `AAS_UpdatePortalRoutingCache`)

extension AASWorld {
    /// Fills an area cache: a flood out from its area along the reversed reachabilities, through its cluster's
    /// areas and portals, keeping each area's shortest travel time to the area and the reachability it starts with
    /// (`AAS_UpdateAreaRoutingCache`).
    ///
    /// Areas wait in a first-in, first-out list; an area found again with a shorter time has its time changed where
    /// it waits, or joins the list again once it has left. A way is skipped when its travel type or its destination's
    /// contents are outside the cache's flags, when its destination is closed, or when it leaves the cluster. Times
    /// are kept in 16 bits, as id's were.
    ///
    /// - Parameter index: The cache's place in ``AASRouting/caches``.
    mutating func updateAreaRoutingCache(_ index: Int) {
        guard var cache = routing.caches[index] else { return }
        routing.caches[index] = nil
        defer { routing.caches[index] = cache }
        routing.statistics.areaCacheUpdates &+= 1
        routing.statistics.frameUpdates &+= 1
        let count = file.clusters[Int(cache.cluster)].reachabilityAreaCount
        let forbidden = ~cache.travelFlags.rawValue
        let first = clusterAreaNumber(inCluster: cache.cluster, area: cache.area)
        guard first < count else { return }
        routing.areaUpdates[Int(first)].area = cache.area
        routing.areaUpdates[Int(first)].travelTimeRow = nil
        routing.areaUpdates[Int(first)].travelTime = cache.startTravelTime
        routing.areaUpdates[Int(first)].next = nil
        cache.travelTimes[Int(first)] = cache.startTravelTime
        var queue = UpdateQueue(head: Int(first), tail: Int(first))
        while let current = queue.head {
            queue.head = routing.areaUpdates[current].next
            if queue.head == nil { queue.tail = nil }
            routing.areaUpdates[current].isInList = false
            for (position, link) in routing.reversedLinks[Int(routing.areaUpdates[current].area)].enumerated() {
                let reachability = file.reachabilities[Int(link.reachability)]
                if travelFlag(forType: reachability.travelType).rawValue & forbidden != 0 { continue }
                if file.areaSettings[Int(reachability.area)].flags.contains(.disabled) { continue }
                if contentsTravelFlags(ofArea: reachability.area).rawValue & forbidden != 0 { continue }
                let cluster = file.areaSettings[Int(link.area)].cluster
                if cluster > 0, cluster != cache.cluster { continue }
                let slot = Int(clusterAreaNumber(inCluster: cache.cluster, area: link.area))
                if slot >= count { continue }
                // The flood's first area crosses in no time: id's 128 zeros of `startareatraveltimes`.
                let row = routing.areaUpdates[current].travelTimeRow
                let inside = row.map { Int32(routing.areaTravelTimes[$0 + position]) } ?? 0
                let time = UInt16(
                    truncatingIfNeeded: Int32(routing.areaUpdates[current].travelTime) + inside
                        + Int32(reachability.travelTime))
                guard cache.travelTimes[slot] == 0 || cache.travelTimes[slot] > time else { continue }
                cache.travelTimes[slot] = time
                let offset = link.reachability - file.areaSettings[Int(link.area)].firstReachableArea
                cache.reachabilities[slot] = UInt8(truncatingIfNeeded: offset)
                routing.areaUpdates[slot].area = link.area
                routing.areaUpdates[slot].travelTime = time
                routing.areaUpdates[slot].travelTimeRow = routing.travelTimeRowStart[Int(link.reachability)]
                if !routing.areaUpdates[slot].isInList { queue.append(slot, to: &routing.areaUpdates) }
            }
        }
    }

    /// Fills a portal cache: a flood from portal to portal through the clusters, using the area caches of each
    /// cluster for the times across it (`AAS_UpdatePortalRoutingCache`).
    ///
    /// The flood starts in the cache's cluster at its area. From each portal reached it goes on into the cluster on
    /// the portal's other side, adding the longest time through the portal's area. Area caches it needs are made
    /// on the way.
    ///
    /// - Parameter index: The cache's place in ``AASRouting/caches``.
    mutating func updatePortalRoutingCache(_ index: Int) {
        guard let cache = routing.caches[index] else { return }
        routing.statistics.portalCacheUpdates &+= 1
        var times = cache.travelTimes
        let start = file.portals.count
        routing.portalUpdates[start].cluster = cache.cluster
        routing.portalUpdates[start].area = cache.area
        routing.portalUpdates[start].travelTime = cache.startTravelTime
        routing.portalUpdates[start].next = nil
        let startCluster = file.areaSettings[Int(cache.area)].cluster
        if startCluster < 0 { times[Int(-startCluster)] = cache.startTravelTime }
        var queue = UpdateQueue(head: start, tail: start)
        while let current = queue.head {
            queue.head = routing.portalUpdates[current].next
            if queue.head == nil { queue.tail = nil }
            routing.portalUpdates[current].isInList = false
            let update = routing.portalUpdates[current]
            let cluster = file.clusters[Int(update.cluster)]
            let areaCache = areaRoutingCache(cluster: update.cluster, area: update.area, flags: cache.travelFlags)
            for offset in 0..<Int(max(0, cluster.portalCount)) {
                let number = Int(file.portalIndex[Int(cluster.firstPortal) + offset])
                let portal = file.portals[number]
                if portal.area == update.area { continue }
                let slot = clusterAreaNumber(inCluster: update.cluster, area: portal.area)
                if slot >= cluster.reachabilityAreaCount { continue }
                var time = cachedTravelTime(areaCache, Int(slot))
                if time == 0 { continue }
                time &+= routing.portalUpdates[current].travelTime
                guard times[number] == 0 || times[number] > time else { continue }
                times[number] = time
                routing.portalUpdates[number].cluster =
                    portal.frontCluster == update.cluster ? portal.backCluster : portal.frontCluster
                routing.portalUpdates[number].area = portal.area
                routing.portalUpdates[number].travelTime = UInt16(
                    truncatingIfNeeded: Int32(time) + routing.portalMaximumTravelTimes[number])
                if !routing.portalUpdates[number].isInList { queue.append(number, to: &routing.portalUpdates) }
            }
        }
        routing.caches[index]?.travelTimes = times
    }
}

/// The first-in, first-out list of a routing flood, threaded through the flood's update records by their
/// ``AASRoutingUpdate/next`` (the `updateliststart` and `updatelistend` of `be_aas_route.c`).
///
/// ```swift
/// var queue = UpdateQueue(head: first, tail: first)
/// queue.append(slot, to: &routing.areaUpdates)
/// ```
struct UpdateQueue {
    /// The record that leaves the list next, or `nil` when the list is empty.
    var head: Int?

    /// The record that joined the list last, or `nil` when the list is empty.
    var tail: Int?

    /// Adds a record at the end of the list and marks it as waiting.
    ///
    /// - Parameters:
    ///   - record: The record's index in `updates`.
    ///   - updates: The flood's records.
    mutating func append(_ record: Int, to updates: inout [AASRoutingUpdate]) {
        updates[record].next = nil
        updates[record].isInList = true
        if let tail { updates[tail].next = record } else { head = record }
        tail = record
    }
}
