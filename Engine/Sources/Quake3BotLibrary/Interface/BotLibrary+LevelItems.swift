// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`BotInitInfoEntities`, `BotInitLevelItems`, `InitLevelItemHeap`,
// `AllocLevelItem`, `BotUpdateEntityItems`, `BotGoalName`, `BotGetLevelItemGoal`, `BotGetMapLocationGoal`,
// `BotGetNextCampSpotGoal`)

import Quake3Foundation

extension BotLibrary {
    /// Finds the map's locations, camp spots and items for the bots (`BotInitInfoEntities`, `BotInitLevelItems`).
    ///
    /// Every map entity whose class an item of the configuration names becomes a level item, numbered from 1 in
    /// the map's order, with the area a bot goes to for it. An item hanging in the air (spawn flag 1, not in
    /// water, nothing within 32 units below) is only reachable from a jump pad, and is left out when none reaches
    /// it. ``loadMap(_:world:)`` calls it.
    ///
    /// - Parameter world: The world, for traces and messages.
    public mutating func initializeLevelItems(world: some BotLibraryImport) {
        initializeInformationEntities(world: world)
        goals.levelItemCapacity = Int(AASWorld.truncatedInt32(variables.value("max_levelitems", default: "256")))
        goals.levelItems = []
        goals.mapItemCount = 0
        guard let items = goals.items?.items, navigation.isLoaded else { return }
        let entities = navigation.bspEntities
        var entity = entities.next(after: 0)
        while entity != 0 {
            defer { entity = entities.next(after: entity) }
            guard let className = entities.value(forKey: "classname", in: entity, capacity: 128, engine: world) else {
                continue
            }
            let spawnFlags = entities.integer(forKey: "spawnflags", in: entity, engine: world) ?? 0
            guard let info = items.firstIndex(where: { $0.className == className }) else { continue }
            guard var origin = entities.vector(forKey: "origin", in: entity, engine: world) else {
                world.print(.error, "item \(className) without origin\n")
                continue
            }
            var jumpPadArea: Int32 = 0
            if spawnFlags & 1 != 0, world.pointContents(at: origin) & 32 == 0 {
                let below = world.trace(
                    from: origin, mins: items[info].mins, maxs: items[info].maxs, to: origin - Vector3(0, 0, 32),
                    passEntity: -1, contentMask: 1 | 0x10000)
                if below.fraction >= 1 {
                    jumpPadArea = navigation.bestReachableFromJumpPadArea(
                        at: origin, mins: items[info].mins, maxs: items[info].maxs,
                        visualize: variables.value("bot_visualizejumppads", default: "0") != 0, engine: world)
                    if jumpPadArea == 0 { continue }
                }
            }
            guard goals.levelItems.count < goals.levelItemCapacity else {
                world.print(.fatal, "out of level items\n")
                return
            }
            goals.mapItemCount += 1
            var item = LevelItem(number: goals.mapItemCount, itemInfo: Int32(info))
            item.flags = levelItemFlags(of: entity, world: world)
            if className == "item_botroam" {
                item.flags.insert(.roam)
                item.weight = entities.float(forKey: "weight", in: entity, engine: world) ?? 0
            }
            if spawnFlags & 1 == 0,
                !navigation.dropToFloor(&origin, mins: items[info].mins, maxs: items[info].maxs, engine: world)
            {
                world.print(.message, "\(className) in solid at (\(Self.printed(origin)))\n")
            }
            item.origin = origin
            if jumpPadArea != 0 {
                (item.goalArea, item.goalOrigin) = (jumpPadArea, origin)
            } else {
                (item.goalArea, item.goalOrigin) = navigation.bestReachableArea(
                    at: origin, mins: items[info].mins, maxs: items[info].maxs, engine: world)
                if item.goalArea == 0 {
                    world.print(.message, "\(className) not reachable for bots at (\(Self.printed(origin)))\n")
                }
            }
            goals.levelItems.insert(item, at: 0)
        }
        world.print(.message, "found \(goals.mapItemCount) level items\n")
    }

    /// Returns a map item's `notfree`, `notteam`, `notsingle` and `notbot` keys as flags.
    ///
    /// - Parameters:
    ///   - entity: The map entity.
    ///   - world: The world, for messages.
    /// - Returns: The flags.
    private func levelItemFlags(of entity: Int32, world: some BotLibraryImport) -> LevelItemFlags {
        let keys: [(String, LevelItemFlags)] = [
            ("notfree", .notFreeForAll), ("notteam", .notTeam), ("notsingle", .notSinglePlayer), ("notbot", .notBot),
        ]
        var flags = LevelItemFlags()
        for (key, flag) in keys where (navigation.bspEntities.integer(forKey: key, in: entity, engine: world) ?? 0) != 0
        {
            flags.insert(flag)
        }
        return flags
    }

    /// Finds the map's `target_location` and `info_camp` entities (`BotInitInfoEntities`).
    ///
    /// - Parameter world: The world, for areas and messages.
    private mutating func initializeInformationEntities(world: some BotLibraryImport) {
        goals.locations = []
        goals.campSpots = []
        let entities = navigation.bspEntities
        var entity = entities.next(after: 0)
        while entity != 0 {
            defer { entity = entities.next(after: entity) }
            let className = entities.value(forKey: "classname", in: entity, capacity: 128, engine: world)
            let origin = entities.vector(forKey: "origin", in: entity, engine: world) ?? .zero
            let name = entities.value(forKey: "message", in: entity, capacity: 128, engine: world) ?? ""
            if className == "target_location" {
                let area = navigation.areaNumber(at: origin, engine: world)
                goals.locations.insert(MapLocation(origin: origin, area: area, name: name), at: 0)
            } else if className == "info_camp" {
                let number = { (key: String) in entities.float(forKey: key, in: entity, engine: world) ?? 0 }
                let spot = CampSpot(
                    origin: origin, area: navigation.areaNumber(at: origin, engine: world), name: name,
                    range: number("range"), weight: number("weight"), wait: number("wait"),
                    random: number("random"))
                guard spot.area != 0 else {
                    world.print(.message, "camp spot at \(Self.printed(origin)) in solid\n")
                    continue
                }
                goals.campSpots.insert(spot, at: 0)
            }
        }
        if developer != 0 {
            world.print(.message, "\(goals.locations.count) map locations\n")
            world.print(.message, "\(goals.campSpots.count) camp spots\n")
        }
    }

    /// Returns a point as id's `%1.1f %1.1f %1.1f` prints it.
    ///
    /// - Parameter point: The point.
    /// - Returns: The three numbers with one decimal, separated by spaces.
    static func printed(_ point: Vector3) -> String {
        (0..<3).map { Double(point[$0]).fixedPointText(fractionDigits: 1) }.joined(separator: " ")
    }

    /// Returns the name of the level item with a goal number (`BotGoalName`).
    ///
    /// - Parameter number: The goal number.
    /// - Returns: The item's name, empty when there is no such item, or `nil` before setup, when id left the
    ///   game's buffer alone.
    public func goalName(_ number: Int32) -> String? {
        guard let items = goals.items else { return nil }
        guard let item = goals.levelItems.first(where: { $0.number == number }) else { return "" }
        return items.items[Int(item.itemInfo)].name
    }

    /// Returns the goal for the next level item after a goal number with a name (`BotGetLevelItemGoal`).
    ///
    /// The search starts after the item numbered `index` in the list, or at the list's start when `index` is
    /// negative or matches none, and skips items the game type or bots leave out. The name is compared without
    /// case.
    ///
    /// The goal's ``BotGoal/itemInfo`` is left as it was, as id left it.
    ///
    /// - Parameters:
    ///   - index: The goal number to search after, or -1.
    ///   - name: The item's name.
    ///   - goal: The goal to fill.
    /// - Returns: The item's goal number, or -1 when there is none.
    public func levelItemGoal(after index: Int32, named name: String, into goal: inout BotGoal) -> Int32 {
        guard let items = goals.items else { return -1 }
        var start = 0
        if index >= 0, let position = goals.levelItems.firstIndex(where: { $0.number == index }) {
            start = position + 1
        } else if index >= 0 {
            return -1
        }
        for item in goals.levelItems[start...] where goals.isInPlay(item) {
            let info = items.items[Int(item.itemInfo)]
            guard info.name.gameBytes.map(Self.lowercased) == name.gameBytes.map(Self.lowercased) else { continue }
            goal.area = item.goalArea
            goal.origin = item.goalOrigin
            goal.entity = item.entity
            goal.mins = info.mins
            goal.maxs = info.maxs
            goal.number = item.number
            goal.flags = item.timeout != 0 ? [.item, .dropped] : .item
            return item.number
        }
        return -1
    }

    /// Returns a byte in lower case, as `Q_stricmp` compares.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: `A` to `Z` as `a` to `z`; anything else unchanged.
    static func lowercased(_ byte: UInt8) -> UInt8 { byte >= 65 && byte <= 90 ? byte + 32 : byte }

    /// Returns the goal for a map location by name, compared without case (`BotGetMapLocationGoal`).
    ///
    /// Only the goal's area, origin, entity and box change, as in id's code.
    ///
    /// - Parameters:
    ///   - name: The location's name.
    ///   - goal: The goal to fill with a 16-unit box at the location.
    /// - Returns: `true` if there is such a location; otherwise, `false`.
    public func mapLocationGoal(named name: String, into goal: inout BotGoal) -> Bool {
        guard
            let location = goals.locations.first(where: {
                $0.name.gameBytes.map(Self.lowercased) == name.gameBytes.map(Self.lowercased)
            })
        else { return false }
        goal.area = location.area
        goal.origin = location.origin
        goal.entity = 0
        goal.mins = Vector3(-8, -8, -8)
        goal.maxs = Vector3(8, 8, 8)
        return true
    }

    /// Returns the goal for the camp spot after a number (`BotGetNextCampSpotGoal`).
    ///
    /// Only the goal's area, origin, entity and box change, as in id's code.
    ///
    /// - Parameters:
    ///   - number: The number the last call returned, 0 for the first spot.
    ///   - goal: The goal to fill with a 16-unit box at the spot.
    /// - Returns: The number to pass next time, or 0 when there are no more.
    public func nextCampSpotGoal(after number: Int32, into goal: inout BotGoal) -> Int32 {
        let start = max(number, 0)
        guard Int(start) < goals.campSpots.count else { return 0 }
        let spot = goals.campSpots[Int(start)]
        goal.area = spot.area
        goal.origin = spot.origin
        goal.mins = Vector3(-8, -8, -8)
        goal.entity = 0
        goal.maxs = Vector3(8, 8, 8)
        return start + 1
    }
}
