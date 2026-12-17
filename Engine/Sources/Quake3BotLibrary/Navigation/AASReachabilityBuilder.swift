// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_reach.c (`AAS_ContinueInitReachability`, `AAS_SetWeaponJumpAreaFlags`,
// `AAS_TravelFlagsForTeam`)

import Quake3Foundation

extension AASWorld {
    /// The classes of the items a bot may weapon jump to (`AAS_SetWeaponJumpAreaFlags`).
    static let weaponJumpItems: Set<String> = [
        "item_armor_body", "item_armor_combat", "item_health_mega", "weapon_grenadelauncher",
        "weapon_rocketlauncher", "weapon_lightning", "weapon_plasmagun", "weapon_railgun", "weapon_bfg", "item_quad",
        "item_regen", "item_invulnerability",
    ]

    /// Makes the reachabilities of the next areas; returns `true` while the work isn't finished
    /// (`AAS_ContinueInitReachability`).
    ///
    /// ``AASRouting/reachabilityAreaCount`` counts the work: 1 when it starts (area 0 is a dummy), one more for each
    /// area done, the number of areas once every area is done, one more after the frame that prints that, and two
    /// more after the frame that makes the reachabilities of the map's entities and stores them all
    /// (``storeReachabilities()``). A frame stops after the area that takes the progress past another thousandth
    /// of the areas, printed with a carriage return as id's was. id's frames also stopped after a second of work
    /// (`Sys_MilliSeconds`); the port's don't, so its frames are the same on every machine (see
    /// `Reference/DIFFERENCES.md`).
    ///
    /// For each area, every other area is tried in turn: swimming, walking on an equal floor, stepping, barrier and
    /// water jumps and walking off a ledge, ladders, then jumps, the first that works taking it. Then, unless the
    /// area is a teleporter or jump pad, grapple hook (with `grapplereach`) and rocket jumps to every area. Jump
    /// pad areas get none here, and teleporter areas only lead to other teleporters and jump pads.
    ///
    /// - Parameter engine: Where progress is printed, and what the paths are traced through.
    /// - Returns: `true` if the reachabilities are not finished, or were stored this frame.
    mutating func continueReachability(engine: some BotLibraryImport) -> Bool {
        guard isLoaded else { return false }
        let areaCount = Int32(file.areas.count)
        if routing.reachabilityAreaCount >= areaCount + 2 { return false }
        if routing.reachabilityAreaCount == 1 {
            engine.print(.message, "calculating reachability...\n")
            construction.lastPercentage = 0
        }
        let limit = routing.reachabilityAreaCount + 2000
        var area = routing.reachabilityAreaCount
        while area < areaCount, area < limit {
            routing.reachabilityAreaCount += 1
            defer { area += 1 }
            if file.areaSettings[Int(area)].contents.contains(.jumpPad) { continue }
            // id's loop went on to the next area from a teleporter without checking the progress.
            if !makeReachabilities(from: area, engine: engine) { continue }
            if routing.reachabilityAreaCount * 1000 / areaCount > construction.lastPercentage { break }
        }
        if routing.reachabilityAreaCount == areaCount {
            engine.print(.message, "\r 100.0%")
            engine.print(.message, "\nplease wait while storing reachability...\n")
            routing.reachabilityAreaCount += 1
        } else if routing.reachabilityAreaCount == areaCount + 1 {
            for area in Int32(1)..<max(1, areaCount) where !file.areaSettings[Int(area)].contents.contains(.jumpPad) {
                makeWalkOffLedgeReachabilities(from: area, engine: engine)
            }
            makeJumpPadReachabilities(engine: engine)
            makeTeleporterReachabilities(engine: engine)
            makeElevatorReachabilities(engine: engine)
            makeBobbingReachabilities(engine: engine)
            storeReachabilities()
            construction.lists = []
            construction.heapCount = 0
            routing.reachabilityAreaCount += 1
            engine.print(.message, "calculating clusters...\n")
        } else {
            construction.lastPercentage = routing.reachabilityAreaCount * 1000 / areaCount
            let tenths = construction.lastPercentage
            let text = "\(tenths / 10).\(tenths % 10)"
            engine.print(.message, "\r" + String(repeating: " ", count: max(0, 6 - text.count)) + text + "%")
        }
        return true
    }

    /// Makes the reachabilities from one area to every other, as one step of ``continueReachability(engine:)``
    /// does; returns `false` when the area is a teleporter or jump pad, which gets no grapple or weapon jumps.
    ///
    /// - Parameters:
    ///   - area: The area, which is not a jump pad.
    ///   - engine: Where messages are printed, and what the paths are traced through.
    /// - Returns: Whether the area was an ordinary one.
    private mutating func makeReachabilities(from area: Int32, engine: some BotLibraryImport) -> Bool {
        let areaCount = Int32(file.areas.count)
        let entrances: AASAreaContents = [.teleporter, .jumpPad]
        let isEntrance = !file.areaSettings[Int(area)].contents.isDisjoint(with: entrances)
        for other in Int32(1)..<max(1, areaCount) where other != area {
            if isEntrance, file.areaSettings[Int(other)].contents.isDisjoint(with: entrances) { continue }
            if construction.hasReachability(from: area, to: other) { continue }
            if makeSwimReachability(from: area, to: other, engine: engine) { continue }
            if makeEqualFloorReachability(from: area, to: other, engine: engine) { continue }
            if makeStepReachability(from: area, to: other, engine: engine) { continue }
            if makeLadderReachability(from: area, to: other, engine: engine) { continue }
            _ = makeJumpReachability(from: area, to: other, engine: engine)
        }
        if isEntrance { return false }
        for other in Int32(1)..<max(1, areaCount) where other != area {
            if construction.hasReachability(from: area, to: other) { continue }
            if construction.makesGrappleReachabilities {
                makeGrappleReachability(from: area, to: other, engine: engine)
            }
            _ = makeWeaponJumpReachability(from: area, to: other, engine: engine)
        }
        return true
    }

    /// Marks the areas a bot may weapon jump to: those of the good items and every jump pad
    /// (`AAS_SetWeaponJumpAreaFlags`).
    ///
    /// An item that isn't suspended (`spawnflags` bit 1) is dropped to the floor first, with a message when it is
    /// in solid; its area is the best reachable area for a 30-unit cube there. The count is printed.
    ///
    /// - Parameter engine: Where messages are printed, and what the items are traced in.
    mutating func markWeaponJumpAreas(engine: some BotLibraryImport) {
        let mins = Vector3(-15, -15, -15)
        let maxs = Vector3(15, 15, 15)
        var count = 0
        var entity = bspEntities.next(after: 0)
        while entity != 0 {
            defer { entity = bspEntities.next(after: entity) }
            guard
                let name = bspEntities.value(
                    forKey: "classname", in: entity, capacity: BSPEntities.valueCapacity, engine: engine),
                Self.weaponJumpItems.contains(name),
                var origin = bspEntities.vector(forKey: "origin", in: entity, engine: engine)
            else { continue }
            let flags = bspEntities.integer(forKey: "spawnflags", in: entity, engine: engine) ?? 0
            if flags & 1 == 0, !dropToFloor(&origin, mins: mins, maxs: maxs, engine: engine) {
                let place = [origin.x, origin.y, origin.z].map { Double($0).fixedPointText(fractionDigits: 1) }
                engine.print(.message, "\(name) in solid at (\(place.joined(separator: " ")))\n")
            }
            let area = bestReachableArea(at: origin, mins: mins, maxs: maxs, engine: engine).area
            file.areaSettings[Int(area)].flags.insert(.weaponJump)
            count += 1
        }
        for area in file.areaSettings.indices.dropFirst() where file.areaSettings[area].contents.contains(.jumpPad) {
            file.areaSettings[area].flags.insert(.weaponJump)
            count += 1
        }
        engine.print(.message, "\(count) weapon jump areas\n")
    }

    /// Returns the travel flags an entity's `bot_notteam` key gives the reachabilities it makes
    /// (`AAS_TravelFlagsForTeam`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: ``AASTravelFlags/notTeam1`` for 1, ``AASTravelFlags/notTeam2`` for 2, otherwise nothing, as bits
    ///   to add to a travel type.
    func teamTravelFlags(ofEntity entity: Int32, engine: some BotLibraryImport) -> Int32 {
        switch bspEntities.integer(forKey: "bot_notteam", in: entity, engine: engine) {
        case 1: AASTravelFlags.notTeam1.rawValue
        case 2: AASTravelFlags.notTeam2.rawValue
        default: 0
        }
    }

    /// Returns the class of a map entity, or `nil` when it has none.
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The `classname` value.
    func className(ofEntity entity: Int32, engine: some BotLibraryImport) -> String? {
        bspEntities.value(forKey: "classname", in: entity, capacity: BSPEntities.valueCapacity, engine: engine)
    }

    /// Returns a map entity's value for a key, cut as id's 128-byte buffers cut it, or `nil` when it has none.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - entity: The entity's number.
    ///   - engine: Where a number out of range is reported.
    /// - Returns: The value.
    func entityValue(_ key: String, of entity: Int32, engine: some BotLibraryImport) -> String? {
        bspEntities.value(forKey: key, in: entity, capacity: BSPEntities.valueCapacity, engine: engine)
    }
}
