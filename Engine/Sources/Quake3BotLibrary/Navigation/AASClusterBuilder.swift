// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_cluster.c (`AAS_InitClustering`, `AAS_CreatePortals`, `AAS_FindClusters`,
// `AAS_FloodClusterAreas_r`, `AAS_FloodClusterAreasUsingReachabilities`, `AAS_UpdatePortal`,
// `AAS_NumberClusterAreas`, `AAS_TestPortals`)

import Quake3Foundation

/// The portals and clusters being made by one round of clustering, before they become the file's lumps.
///
/// id's code allocated the three arrays cleared at their largest sizes and counted how many were used; these
/// arrays grow instead, and an entry a later round makes again is overwritten, so what a failed round left
/// behind lasts as it did in id's memory. Portal 0 and cluster 0 are dummies.
///
/// ```swift
/// var state = AASClusterState()
/// state.startRound()
/// ```
struct AASClusterState {
    /// The largest number of portals, of portal index entries and of clusters (`AAS_MAX_PORTALS` and the others).
    static let capacity = 65_536

    /// The portals made, the dummy first.
    var portals = [
        AASPortal(area: 0, frontCluster: 0, backCluster: 0, frontClusterAreaNumber: 0, backClusterAreaNumber: 0)
    ]

    /// The number of portals in use, the dummy included (`numportals`).
    var portalCount: Int32 = 1

    /// Each cluster's portals, a cluster's in a row (`portalindex`).
    var portalIndex: [Int32] = []

    /// The number of portal index entries in use (`portalindexsize`).
    var portalIndexSize: Int32 = 0

    /// The clusters made, the dummy first.
    var clusters = [AASCluster(areaCount: 0, reachabilityAreaCount: 0, portalCount: 0, firstPortal: 0)]

    /// The number of clusters in use, the dummy included (`numclusters`).
    var clusterCount: Int32 = 1

    /// Starts a round of clustering again: the dummy portal and cluster alone, and an empty portal index.
    mutating func startRound() {
        portalCount = 1
        portalIndexSize = 0
        clusterCount = 1
    }

    /// Accesses portal `number`, adding cleared portals up to it when it is past the end.
    ///
    /// - Parameter number: The portal's number.
    /// - Returns: The portal.
    subscript(portal number: Int32) -> AASPortal {
        get { portals[Int(number)] }
        set {
            while portals.count <= Int(number) { portals.append(portals[0]) }
            portals[Int(number)] = newValue
        }
    }

    /// Accesses cluster `number`, adding cleared clusters up to it when it is past the end.
    ///
    /// - Parameter number: The cluster's number.
    /// - Returns: The cluster.
    subscript(cluster number: Int32) -> AASCluster {
        get { clusters[Int(number)] }
        set {
            while clusters.count <= Int(number) { clusters.append(clusters[0]) }
            clusters[Int(number)] = newValue
        }
    }
}

extension AASWorld {
    /// Divides the map into clusters joined by portal areas, when the file has none or making them is forced
    /// (`AAS_InitClustering`).
    ///
    /// A file with clusters keeps them unless `forceclustering` or `forcereachability` is set. Otherwise view
    /// portals become cluster portals again, the forced portal areas are counted, possible portals are found
    /// (``findPossiblePortals(engine:)``) and marked as view portals too, and rounds of clustering run until one
    /// works: each makes a portal of every cluster portal area and floods clusters through the reachabilities; a
    /// round fails, and takes away one portal area's flag, when a portal would join more than two clusters or
    /// lacks one on a side. The file will then be written, and the counts and the routing's cost are printed.
    ///
    /// ```swift
    /// world.initializeClustering(engine: engine)
    /// ```
    ///
    /// - Parameter engine: Where messages are printed.
    mutating func initializeClustering(engine: some BotLibraryImport) {
        guard isLoaded else { return }
        if file.clusters.count >= 1, !routingVariables.forceClustering, !routingVariables.forceReachability { return }
        let areaCount = file.areaSettings.count
        for area in 1..<max(1, areaCount) where file.areaSettings[area].contents.contains(.viewPortal) {
            file.areaSettings[area].contents.insert(.clusterPortal)
        }
        let forced = (1..<max(1, areaCount)).count { file.areaSettings[$0].contents.contains(.clusterPortal) }
        engine.print(.message, "\(Self.padded(forced)) forced portal areas\n")
        removeClusterAreas()
        findPossiblePortals(engine: engine)
        for area in 1..<max(1, areaCount) where file.areaSettings[area].contents.contains(.clusterPortal) {
            file.areaSettings[area].contents.insert(.viewPortal)
        }
        var state = AASClusterState()
        var removed: Int32 = 0
        engine.print(.message, "\r\(Self.padded(removed)) removed portal areas")
        while true {
            engine.print(.message, "\r\(Self.padded(removed))")
            state.startRound()
            createPortals(&state, engine: engine)
            removed += 1
            if !findClusters(&state, engine: engine) { continue }
            if !testPortals(state) { continue }
            break
        }
        engine.print(.message, "\n")
        construction.savesFile = true
        file.portals = Array(state.portals.prefix(Int(state.portalCount)))
        file.portalIndex = Array(state.portalIndex.prefix(Int(state.portalIndexSize)))
        file.clusters = Array(state.clusters.prefix(Int(state.clusterCount)))
        reportClusters(engine: engine)
    }

    /// Prints the counts of portals, clusters and reachability areas, and the routing's cost.
    ///
    /// - Parameter engine: Where the counts are printed.
    private func reportClusters(engine: some BotLibraryImport) {
        engine.print(.message, "\(Self.padded(Int32(file.portals.count))) portals created\n")
        engine.print(.message, "\(Self.padded(Int32(file.clusters.count))) clusters created\n")
        for (number, cluster) in file.clusters.enumerated().dropFirst() {
            engine.print(.message, "cluster \(number) has \(cluster.reachabilityAreaCount) reachability areas\n")
        }
        var areas: Int32 = 0
        var total: Int32 = 0
        for cluster in file.clusters {
            areas &+= cluster.reachabilityAreaCount
            total &+= cluster.reachabilityAreaCount &* cluster.reachabilityAreaCount
        }
        total &+= areas &* Int32(file.portals.count)
        engine.print(.message, "\(Self.padded(areas)) total reachability areas\n")
        engine.print(.message, "\(Self.padded(total &* 3)) AAS memory/CPU usage (the lower the better)\n")
    }

    /// Returns a number right-aligned in six characters, as C's `%6d` writes it.
    ///
    /// ```swift
    /// AASWorld.padded(42)  // "    42"
    /// ```
    ///
    /// - Parameter number: The number.
    /// - Returns: The text.
    static func padded(_ number: some BinaryInteger) -> String {
        let text = String(number)
        return String(repeating: " ", count: max(0, 6 - text.count)) + text
    }

    /// Takes every area out of its cluster (`AAS_RemoveClusterAreas`).
    private mutating func removeClusterAreas() {
        for area in 1..<max(1, file.areaSettings.count) { file.areaSettings[area].cluster = 0 }
    }

    /// Makes a portal of every cluster portal area, in area order (`AAS_CreatePortals`).
    ///
    /// - Parameters:
    ///   - state: The round's portals.
    ///   - engine: Where a full portal list is reported.
    private func createPortals(_ state: inout AASClusterState, engine: some BotLibraryImport) {
        for area in 1..<max(1, file.areaSettings.count) where file.areaSettings[area].contents.contains(.clusterPortal)
        {
            if state.portalCount >= AASClusterState.capacity {
                engine.print(.fatal, "AAS_MAX_PORTALS")
                return
            }
            // A portal made again keeps its old area numbers until the clusters number them (id's memory).
            var portal =
                state.portals.indices.contains(Int(state.portalCount))
                ? state[portal: state.portalCount] : state.portals[0]
            portal.area = Int32(area)
            portal.frontCluster = 0
            portal.backCluster = 0
            state[portal: state.portalCount] = portal
            state.portalCount += 1
        }
    }

    /// Floods a cluster from every area with reachabilities that isn't in one yet, in area order; returns
    /// `false` when a round failed (`AAS_FindClusters`).
    ///
    /// - Parameters:
    ///   - state: The round's portals and clusters.
    ///   - engine: Where errors are reported.
    /// - Returns: Whether every cluster was made.
    private mutating func findClusters(_ state: inout AASClusterState, engine: some BotLibraryImport) -> Bool {
        removeClusterAreas()
        for area in Int32(1)..<Int32(max(1, file.areaSettings.count)) {
            let settings = file.areaSettings[Int(area)]
            if settings.cluster != 0 || settings.reachableAreaCount == 0 || settings.contents.contains(.clusterPortal) {
                continue
            }
            if state.clusterCount >= AASClusterState.capacity {
                engine.print(.fatal, "AAS_MAX_CLUSTERS")
                return false
            }
            let number = state.clusterCount
            state[cluster: number] = AASCluster(
                areaCount: 0, reachabilityAreaCount: 0, portalCount: 0, firstPortal: state.portalIndexSize)
            guard floodCluster(from: area, number, &state, engine: engine),
                floodClusterThroughReachabilities(number, &state, engine: engine)
            else { return false }
            numberClusterAreas(number, &state)
            state.clusterCount += 1
        }
        return true
    }

    /// Floods a cluster through the reachabilities from an area, depth first as id's recursion did; returns
    /// `false` when a round failed (`AAS_FloodClusterAreas_r`).
    ///
    /// An area already in the cluster stops the flood there; one in another cluster is an error, as a
    /// reachability between two clusters goes only one way. A portal area isn't added but gains the cluster
    /// (``updatePortal(of:cluster:_:engine:)``). Every other area joins the cluster and the flood goes on through
    /// its reachabilities in order.
    ///
    /// - Parameters:
    ///   - start: The area to flood from.
    ///   - cluster: The cluster's number.
    ///   - state: The round's portals and clusters.
    ///   - engine: Where errors are reported.
    /// - Returns: Whether the flood worked.
    mutating func floodCluster(
        from start: Int32, _ cluster: Int32, _ state: inout AASClusterState, engine: some BotLibraryImport
    ) -> Bool {
        var stack: [(area: Int32, next: Int32)] = []
        switch enterCluster(start, cluster, &state, engine: engine) {
        case .some(let result): return result
        case .none: stack.append((start, 0))
        }
        while let (area, next) = stack.last {
            let settings = file.areaSettings[Int(area)]
            guard next < settings.reachableAreaCount else {
                stack.removeLast()
                continue
            }
            stack[stack.count - 1].next += 1
            let target = file.reachabilities[Int(settings.firstReachableArea + next)].area
            if target == 0 { continue }
            switch enterCluster(target, cluster, &state, engine: engine) {
            case .some(false): return false
            case .some(true): continue
            case .none: stack.append((target, 0))
            }
        }
        return true
    }

    /// Enters an area into a cluster's flood: `nil` when it joined and its reachabilities are to be flooded,
    /// otherwise whether the flood may go on.
    ///
    /// - Parameters:
    ///   - area: The area.
    ///   - cluster: The cluster's number.
    ///   - state: The round's portals and clusters.
    ///   - engine: Where errors are reported.
    /// - Returns: `nil` when the area joined; `true` or `false` when it stops the flood there or the round.
    private mutating func enterCluster(
        _ area: Int32, _ cluster: Int32, _ state: inout AASClusterState, engine: some BotLibraryImport
    ) -> Bool? {
        guard area > 0, Int(area) < file.areas.count else {
            engine.print(.fatal, "AAS_FloodClusterAreas_r: areanum out of range")
            return false
        }
        let current = file.areaSettings[Int(area)].cluster
        if current > 0 {
            if current == cluster { return true }
            engine.print(.fatal, "cluster \(cluster) touched cluster \(current) at area \(area)\r\n")
            return false
        }
        if file.areaSettings[Int(area)].contents.contains(.clusterPortal) {
            return updatePortal(of: area, cluster: cluster, &state, engine: engine)
        }
        file.areaSettings[Int(area)].cluster = cluster
        file.areaSettings[Int(area)].clusterAreaNumber = state[cluster: cluster].areaCount
        state[cluster: cluster].areaCount += 1
        return nil
    }
}
