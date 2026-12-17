// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`aas_lreachability_t`, `AAS_SetupReachabilityHeap`, `AAS_AllocReachability`,
// `AAS_FreeReachability`, `AAS_ReachabilityExists`, `AAS_StoreReachability`, the statics of
// `AAS_ContinueInitReachability`, `calcgrapplereach`), botlib/be_aas_def.h (`savefile`)

import Quake3FileSystem
import Quake3Foundation

/// The work of making a map's reachabilities again, carried from frame to frame (the reachability globals of
/// `be_aas_reach.c`).
///
/// ``AASWorld/initializeReachability(files:engine:)`` starts it when a file has no reachabilities or
/// `forcereachability` is set; each frame's ``AASWorld/continueReachability(engine:)`` then adds the
/// reachabilities of up to a thousandth of the areas to ``lists``, and the last frame stores them in the file and
/// clears the lists. id's library kept a linked list for each area, newest first, in a heap of 65,536 links; the
/// port keeps an array for each area, oldest first, and counts the links the heap would hold.
///
/// ```swift
/// if !world.construction.hasReachability(from: area, to: other) { world.addReachability(link, from: area) }
/// ```
struct AASConstruction: Sendable {
    /// The number of links id's heap held (`AAS_MAX_REACHABILITYSIZE`).
    static let heapCapacity = 65_536

    /// The reachabilities made so far from each area, oldest first, indexed by area (`areareachability`).
    var lists: [[AASReachability]] = []

    /// The number of links taken from id's heap (`numlreachabilities`), the lists' and the temporary ones'.
    var heapCount = 0

    /// The last thousandth of the areas whose progress was printed (`lastpercentage`).
    var lastPercentage: Int32 = 0

    /// A Boolean value that indicates whether grapple hook reachabilities are made, from the library's
    /// `grapplereach` variable (`calcgrapplereach`).
    var makesGrappleReachabilities = false

    /// A Boolean value that indicates whether the map's file is written once it is ready, set when the
    /// reachabilities are made again (`aasworld.savefile`).
    var savesFile = false

    /// The game's files, which a made file is written to, from the last map loaded.
    var files: GameFileSystem?

    /// Takes a link from id's heap; returns `false` when the heap is empty (`AAS_AllocReachability`).
    ///
    /// Taking the last link prints id's fatal message, once, but still gives the link.
    ///
    /// - Parameter engine: Where the message is printed.
    /// - Returns: `true` if a link was taken.
    mutating func allocate(engine: some BotLibraryImport) -> Bool {
        guard heapCount < Self.heapCapacity else { return false }
        if heapCount == Self.heapCapacity - 1 { engine.print(.fatal, "AAS_MAX_REACHABILITYSIZE") }
        heapCount += 1
        return true
    }

    /// Returns `true` if a reachability from `area` to `other` has been made; otherwise, `false`
    /// (`AAS_ReachabilityExists`).
    ///
    /// - Parameters:
    ///   - area: The area the reachability starts in.
    ///   - other: The area it leads to.
    /// - Returns: Whether such a reachability is in the area's list.
    func hasReachability(from area: Int32, to other: Int32) -> Bool {
        lists[Int(area)].contains { $0.area == other }
    }
}

extension AASWorld {
    /// A Boolean value that indicates whether the map's file is written once it is ready, because its
    /// reachabilities or clusters were made again (`aasworld.savefile`).
    public var savesFile: Bool { construction.savesFile }

    /// Adds a made reachability to an area's list, taking a link from id's heap; returns `false` when the heap is
    /// empty and nothing was added.
    ///
    /// - Parameters:
    ///   - reachability: The reachability.
    ///   - area: The area it starts in.
    ///   - engine: Where a full heap is reported.
    /// - Returns: `true` if the reachability was added.
    @discardableResult
    mutating func addReachability(
        _ reachability: AASReachability, from area: Int32, engine: some BotLibraryImport
    ) -> Bool {
        guard construction.allocate(engine: engine) else { return false }
        construction.lists[Int(area)].append(reachability)
        return true
    }

    /// Replaces the file's reachabilities with the lists made, each area's newest first, after a dummy at 0
    /// (`AAS_StoreReachability`).
    ///
    /// Every area's first reachability and count are set, area 0's too.
    mutating func storeReachabilities() {
        var stored = [
            AASReachability(area: 0, face: 0, edge: 0, start: .zero, end: .zero, travelType: 0, travelTime: 0)
        ]
        for area in file.areaSettings.indices {
            file.areaSettings[area].firstReachableArea = Int32(stored.count)
            let list = area < construction.lists.count ? construction.lists[area] : []
            file.areaSettings[area].reachableAreaCount = Int32(list.count)
            stored.append(contentsOf: list.reversed())
        }
        file.reachabilities = stored
    }

    /// Returns the travel time a C conversion of `value` to `unsigned short` gives on arm64: whole hundredths cut
    /// towards zero, 0 below zero, the low 16 bits of larger numbers.
    ///
    /// - Parameter value: The time in hundredths of a second.
    /// - Returns: The stored time.
    static func travelTime(_ value: Float) -> UInt16 {
        guard !value.isNaN, value > 0 else { return 0 }
        guard value < 4_294_967_296 else { return .max }
        return UInt16(truncatingIfNeeded: UInt32(value))
    }

    /// Returns the travel time a C conversion of `value` to `unsigned short` gives on arm64, for a time computed
    /// in double precision.
    ///
    /// - Parameter value: The time in hundredths of a second.
    /// - Returns: The stored time.
    static func travelTime(_ value: Double) -> UInt16 {
        guard !value.isNaN, value > 0 else { return 0 }
        guard value < 4_294_967_296 else { return .max }
        return UInt16(truncatingIfNeeded: UInt32(value))
    }

    /// Returns the whole number a C conversion of a double to `int` gives on arm64: cut towards zero, saturated at
    /// the ends, 0 for not-a-number.
    ///
    /// - Parameter value: The number.
    /// - Returns: The whole number.
    static func truncatedInt32(_ value: Double) -> Int32 {
        guard !value.isNaN else { return 0 }
        if value >= 2_147_483_648 { return .max }
        if value <= -2_147_483_648 { return .min }
        return Int32(value)
    }
}
