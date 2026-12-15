// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Collision
import Quake3Foundation

/// Where in the map an entity is, which says who can see it (`svEntity_t`, `server.h`).
///
/// ```swift
/// let place = EntityPlace(leafs: list, in: map)
/// place.clusters.contains { map.canSee($0, from: viewer) }
/// ```
struct EntityPlace: Equatable, Sendable {
    /// The most clusters that are kept (`MAX_ENT_CLUSTERS`).
    static let clusterLimit = 16

    /// The first ``clusterLimit`` clusters it touches.
    ///
    /// One can be there twice.
    private(set) var clusters: [Int] = []

    /// The last cluster it touches, when ``clusters`` may not have all; otherwise, 0.
    private(set) var lastCluster = 0

    /// An area it is in, or −1 for none.
    ///
    /// An entity that was never linked has 0 here and in ``secondArea``, as id's cleared memory does.
    private(set) var area = 0

    /// Another area it is in, or −1 for none.
    ///
    /// Only a door should be in two.
    private(set) var secondArea = 0

    /// A Boolean value that indicates whether it is in more areas than the two that are kept.
    private(set) var isInThreeAreas = false

    /// Creates the place of an entity that was never linked.
    init() {}

    /// Creates a place from the leafs that an entity touches (`SV_LinkEntity`, `sv_world.c`).
    ///
    /// - Parameters:
    ///   - list: The leafs.
    ///   - map: The map they are in.
    init(leafs list: LeafList, in map: CollisionMap) {
        area = -1
        secondArea = -1
        for area in list.leafs.lazy.map({ map.leafs[$0].area }) where area != -1 {
            if self.area == -1 || self.area == area {
                self.area = area
            } else {
                if secondArea != -1, secondArea != area { isInThreeAreas = true }
                secondArea = area
            }
        }
        clusters = Array(list.leafs.lazy.map { map.leafs[$0].cluster }.filter { $0 != -1 }.prefix(Self.clusterLimit))
        if clusters.count == Self.clusterLimit { lastCluster = map.leafs[list.last].cluster }
    }
}

extension Bounds {
    /// The box in the packed form that clients use to predict movement (`SV_LinkEntity`, `sv_world.c`).
    ///
    /// It has the half width, the depth below the origin and the height above it plus 32, a byte each. Sizes that
    /// don't fit become 1 or 255.
    var packedSize: Int32 {
        let width = Self.packed(maximum.x)
        let depth = Self.packed(-minimum.z)
        let height = Self.packed(maximum.z + 32)
        return height << 16 | depth << 8 | width
    }

    /// Returns a size as a whole number from 1 to 255.
    ///
    /// - Parameter size: The size.
    /// - Returns: The number.
    private static func packed(_ size: Float) -> Int32 {
        // The comparison is also false for a size that isn't a number.
        size >= 1 ? Int32(min(size, 255)) : 1
    }
}
