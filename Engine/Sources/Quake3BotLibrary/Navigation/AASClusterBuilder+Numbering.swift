// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_cluster.c (`AAS_FloodClusterAreasUsingReachabilities`, `AAS_UpdatePortal`,
// `AAS_NumberClusterAreas`, `AAS_TestPortals`)

import Quake3Foundation

extension AASWorld {
    /// Adds to a cluster every area outside clusters and portals with a reachability into a cluster, starting
    /// the search again after each; returns `false` when a round failed
    /// (`AAS_FloodClusterAreasUsingReachabilities`).
    ///
    /// This catches areas whose reachabilities lead into the cluster but that none of its areas reaches.
    ///
    /// - Parameters:
    ///   - cluster: The cluster's number.
    ///   - state: The round's portals and clusters.
    ///   - engine: Where errors are reported.
    /// - Returns: Whether the floods worked.
    mutating func floodClusterThroughReachabilities(
        _ cluster: Int32, _ state: inout AASClusterState, engine: some BotLibraryImport
    ) -> Bool {
        var area: Int32 = 1
        while Int(area) < file.areaSettings.count {
            defer { area += 1 }
            let settings = file.areaSettings[Int(area)]
            if settings.cluster != 0 || settings.contents.contains(.clusterPortal) { continue }
            for offset in 0..<max(0, settings.reachableAreaCount) {
                let target = Int(file.reachabilities[Int(settings.firstReachableArea + offset)].area)
                if file.areaSettings[target].contents.contains(.clusterPortal) { continue }
                if file.areaSettings[target].cluster != 0 {
                    if !floodCluster(from: area, cluster, &state, engine: engine) { return false }
                    area = 0
                    break
                }
            }
        }
        return true
    }

    /// Gives a portal area's portal a cluster on its free side and adds the portal to the cluster's list;
    /// returns `false`, taking away the area's portal flag, when both sides already have other clusters
    /// (`AAS_UpdatePortal`).
    ///
    /// The area's cluster becomes minus its portal's number.
    ///
    /// - Parameters:
    ///   - area: The portal area.
    ///   - cluster: The cluster reaching it.
    ///   - state: The round's portals and clusters.
    ///   - engine: Where errors are reported.
    /// - Returns: Whether the round may go on.
    mutating func updatePortal(
        of area: Int32, cluster: Int32, _ state: inout AASClusterState, engine: some BotLibraryImport
    ) -> Bool {
        guard let number = (Int32(1)..<state.portalCount).first(where: { state[portal: $0].area == area }) else {
            engine.print(.fatal, "no portal of area \(area)")
            return true
        }
        var portal = state[portal: number]
        if portal.frontCluster == cluster || portal.backCluster == cluster { return true }
        if portal.frontCluster == 0 {
            portal.frontCluster = cluster
        } else if portal.backCluster == 0 {
            portal.backCluster = cluster
        } else {
            file.areaSettings[Int(area)].contents.remove(.clusterPortal)
            return false
        }
        state[portal: number] = portal
        if state.portalIndexSize >= AASClusterState.capacity {
            engine.print(.fatal, "AAS_MAX_PORTALINDEXSIZE")
            return true
        }
        file.areaSettings[Int(area)].cluster = -number
        let entry = Int(state[cluster: cluster].firstPortal + state[cluster: cluster].portalCount)
        while state.portalIndex.count <= entry { state.portalIndex.append(0) }
        state.portalIndex[entry] = number
        state.portalIndexSize += 1
        state[cluster: cluster].portalCount += 1
        return true
    }

    /// Numbers a cluster's areas and portals: first the areas with reachabilities, then such portals, then the
    /// areas without, then such portals (`AAS_NumberClusterAreas`).
    ///
    /// The cluster's area count ends as all of them, its reachability area count as the first two kinds.
    ///
    /// - Parameters:
    ///   - cluster: The cluster's number.
    ///   - state: The round's portals and clusters.
    mutating func numberClusterAreas(_ cluster: Int32, _ state: inout AASClusterState) {
        state[cluster: cluster].areaCount = 0
        state[cluster: cluster].reachabilityAreaCount = 0
        for hasReachabilities in [true, false] {
            for area in 1..<max(1, file.areaSettings.count) where file.areaSettings[area].cluster == cluster {
                if (file.areaSettings[area].reachableAreaCount != 0) != hasReachabilities { continue }
                file.areaSettings[area].clusterAreaNumber = state[cluster: cluster].areaCount
                state[cluster: cluster].areaCount += 1
                if hasReachabilities { state[cluster: cluster].reachabilityAreaCount += 1 }
            }
            let first = state[cluster: cluster].firstPortal
            for offset in 0..<state[cluster: cluster].portalCount {
                let number = state.portalIndex[Int(first + offset)]
                var portal = state[portal: number]
                if (file.areaSettings[Int(portal.area)].reachableAreaCount != 0) != hasReachabilities { continue }
                if portal.frontCluster == cluster {
                    portal.frontClusterAreaNumber = state[cluster: cluster].areaCount
                } else {
                    portal.backClusterAreaNumber = state[cluster: cluster].areaCount
                }
                state[portal: number] = portal
                state[cluster: cluster].areaCount += 1
                if hasReachabilities { state[cluster: cluster].reachabilityAreaCount += 1 }
            }
        }
    }

    /// Returns `true` if every portal has a cluster on both sides; otherwise, `false`, taking away the first
    /// failing portal area's flag (`AAS_TestPortals`).
    ///
    /// - Parameter state: The round's portals.
    /// - Returns: Whether the round's portals all work.
    mutating func testPortals(_ state: AASClusterState) -> Bool {
        for number in Int32(1)..<max(1, state.portalCount) {
            let portal = state[portal: number]
            if portal.frontCluster == 0 || portal.backCluster == 0 {
                file.areaSettings[Int(portal.area)].contents.remove(.clusterPortal)
                return false
            }
        }
        return true
    }
}
