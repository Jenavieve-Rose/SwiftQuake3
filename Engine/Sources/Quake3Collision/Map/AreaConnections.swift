// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// Which areas of a map are connected through open doors (`cArea_t` and `areaPortals`, `cm_local.h`).
///
/// A closed door hides everything behind it, so a server doesn't send it. The server has one of these for its map
/// and changes it as doors open and close.
///
/// ```swift
/// var areas = AreaConnections(areaCount: map.areaCount)
/// try areas.adjustPortal(between: 0, and: 1, isOpen: true)
/// areas.areConnected(0, 1)  // true
/// ```
public struct AreaConnections: Equatable, Sendable {
    /// The number of areas.
    public let areaCount: Int

    /// A Boolean value that indicates whether every area counts as connected, for finding faults in maps
    /// (`cm_noAreas`).
    public var ignoresPortals = false

    /// The number of open portals between each two areas: a row of ``areaCount`` numbers for each area.
    private var openPortals: [Int]

    /// The group of connected areas that each area is in (`floodnum`).
    private var groups: [Int]

    /// Creates connections with every portal closed.
    ///
    /// - Parameter areaCount: The number of areas.
    public init(areaCount: Int) {
        self.areaCount = areaCount
        openPortals = Array(repeating: 0, count: areaCount * areaCount)
        groups = Array(0..<areaCount)
    }

    /// The number of bytes that hold a bit for each area.
    public var byteCount: Int { (areaCount + 7) / 8 }

    /// Opens or closes a portal (`CM_AdjustAreaPortalState`, `cm_test.c`).
    ///
    /// Two areas can have several portals between them, and stay connected until all are closed.
    ///
    /// ```swift
    /// try areas.adjustPortal(between: door.area, and: door.otherArea, isOpen: false)
    /// ```
    ///
    /// - Parameters:
    ///   - first: An area. Nothing happens when it is negative.
    ///   - second: The area on the other side. Nothing happens when it is negative.
    ///   - isOpen: `true` to open the portal and `false` to close it.
    /// - Throws: `EngineError.drop(_:)` when there is no such area or the portal isn't open. Nothing changes then.
    public mutating func adjustPortal(between first: Int, and second: Int, isOpen: Bool) throws(EngineError) {
        guard first >= 0, second >= 0 else { return }
        guard first < areaCount, second < areaCount else {
            throw .drop("CM_ChangeAreaPortalState: bad area number")
        }
        let change = isOpen ? 1 : -1
        // An area's portal to itself counts twice, as for id.
        guard openPortals[second * areaCount + first] + (first == second ? 2 : 1) * change >= 0 else {
            throw .drop("CM_AdjustAreaPortalState: negative reference count")
        }
        openPortals[first * areaCount + second] += change
        openPortals[second * areaCount + first] += change
        findGroups()
    }

    /// Returns whether two areas are connected (`CM_AreasConnected`, `cm_test.c`).
    ///
    /// ```swift
    /// guard areas.areConnected(player.area, entity.area) else { return }
    /// ```
    ///
    /// - Parameters:
    ///   - first: An area.
    ///   - second: Another area.
    /// - Returns: `true` when open portals lead from one to the other. An area that doesn't exist isn't connected
    ///   to any, where id stops the game for a number that is too large.
    public func areConnected(_ first: Int, _ second: Int) -> Bool {
        if ignoresPortals { return true }
        guard groups.indices.contains(first), groups.indices.contains(second) else { return false }
        return groups[first] == groups[second]
    }

    /// Sets the bits of every area that is connected to one (`CM_WriteAreaBits`, `cm_test.c`).
    ///
    /// Bits that are set already stay set, so several calls give the areas connected to any of several.
    ///
    /// ```swift
    /// var bits = [UInt8](repeating: 0, count: areas.byteCount)
    /// areas.insertBits(ofAreasConnectedTo: eyeArea, into: &bits)
    /// ```
    ///
    /// - Parameters:
    ///   - area: The area. One that doesn't exist, such as −1, sets every bit.
    ///   - bits: At least ``byteCount`` bytes, the lowest bit of the first for area 0.
    public func insertBits(ofAreasConnectedTo area: Int, into bits: inout [UInt8]) {
        guard !ignoresPortals, groups.indices.contains(area) else {
            for index in 0..<byteCount { bits[index] = .max }
            return
        }
        for other in groups.indices where groups[other] == groups[area] { bits[other / 8] |= 1 << (other % 8) }
    }

    /// Works out which areas are connected (`CM_FloodAreaConnections`, `cm_test.c`).
    private mutating func findGroups() {
        groups = Array(repeating: -1, count: areaCount)
        for start in 0..<areaCount where groups[start] < 0 {
            groups[start] = start
            var waiting = [start]
            while let area = waiting.popLast() {
                for other in 0..<areaCount where groups[other] < 0 && openPortals[area * areaCount + other] > 0 {
                    groups[other] = start
                    waiting.append(other)
                }
            }
        }
    }
}
