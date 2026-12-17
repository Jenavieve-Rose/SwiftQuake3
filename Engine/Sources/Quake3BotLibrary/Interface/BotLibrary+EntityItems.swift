// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_goal.c (`BotUpdateEntityItems`, `ET_ITEM`)

import Quake3Foundation

extension BotLibrary {
    /// Matches the level's items to the game's item entities this frame (`BotUpdateEntityItems`).
    ///
    /// Dropped items whose time is up go first. Then each item entity standing still (its origin is its last
    /// visible origin):
    ///
    /// - An item already linked to it moves with it, or goes when the entity now shows another item's model.
    /// - Otherwise, the first unlinked item in play with the same model within 30 units links to it.
    /// - Otherwise, an item the configuration knows by its model becomes a dropped item for 30 seconds, unless
    ///   its area is a jump pad.
    ///
    /// ```swift
    /// library.updateEntityItems(world: world)
    /// ```
    ///
    /// - Parameter world: The world, for areas and messages.
    public mutating func updateEntityItems(world: some BotLibraryImport) {
        let now = navigation.time
        goals.levelItems.removeAll { $0.timeout != 0 && $0.timeout < now }
        guard let items = goals.items?.items else { return }
        var entity = navigation.nextEntity(after: 0)
        while entity != 0 {
            defer { entity = navigation.nextEntity(after: entity) }
            guard navigation.entityType(entity, engine: world) == 2 else { continue }
            let model = navigation.entityModelIndex(entity, engine: world)
            guard model != 0 else { continue }
            let info = navigation.entityInfo(entity, engine: world)
            guard info.origin == info.lastVisibleOrigin else { continue }
            if moveLinkedItem(of: entity, model: model, origin: info.origin, items: items, world: world) { continue }
            if linkItem(to: entity, model: model, origin: info.origin, items: items, world: world) { continue }
            guard let known = items.firstIndex(where: { $0.modelIndex == model }) else { continue }
            guard goals.levelItems.count < goals.levelItemCapacity else {
                world.print(.fatal, "out of level items\n")
                continue
            }
            var item = LevelItem(number: goals.mapItemCount + entity, itemInfo: Int32(known))
            item.entity = entity
            item.origin = info.origin
            (item.goalArea, item.goalOrigin) = navigation.bestReachableArea(
                at: item.origin, mins: items[known].mins, maxs: items[known].maxs, engine: world)
            if navigation.isJumpPadArea(item.goalArea) { continue }
            item.timeout = navigation.time + 30
            goals.levelItems.insert(item, at: 0)
        }
    }

    /// Updates the level item linked to an entity, if any (the first loop over the items of
    /// `BotUpdateEntityItems`).
    ///
    /// - Parameters:
    ///   - entity: The item entity.
    ///   - model: Its model index.
    ///   - origin: Its origin.
    ///   - items: The item configuration's items.
    ///   - world: The world, for areas.
    /// - Returns: `true` if a linked item was found and kept; `false` when none was, or when it was removed for
    ///   showing another model, after which id goes on to link another item.
    private mutating func moveLinkedItem(
        of entity: Int32, model: Int32, origin: Vector3, items: [ItemInformation], world: some BotLibraryImport
    ) -> Bool {
        guard let index = goals.levelItems.firstIndex(where: { $0.entity != 0 && $0.entity == entity }) else {
            return false
        }
        let info = items[Int(goals.levelItems[index].itemInfo)]
        guard info.modelIndex == model else {
            goals.levelItems.remove(at: index)
            return false
        }
        if origin != goals.levelItems[index].origin {
            goals.levelItems[index].origin = origin
            (goals.levelItems[index].goalArea, goals.levelItems[index].goalOrigin) = navigation.bestReachableArea(
                at: origin, mins: info.mins, maxs: info.maxs, engine: world)
        }
        return true
    }

    /// Links the first unlinked level item in play with an entity's model, within 30 units of it (the second
    /// loop over the items of `BotUpdateEntityItems`).
    ///
    /// - Parameters:
    ///   - entity: The item entity.
    ///   - model: Its model index.
    ///   - origin: Its origin.
    ///   - items: The item configuration's items.
    ///   - world: The world, for areas.
    /// - Returns: `true` if an item was linked; otherwise, `false`.
    private mutating func linkItem(
        to entity: Int32, model: Int32, origin: Vector3, items: [ItemInformation], world: some BotLibraryImport
    ) -> Bool {
        for index in goals.levelItems.indices {
            let item = goals.levelItems[index]
            guard item.entity == 0, goals.isInPlay(item, checkingBots: false) else { continue }
            let info = items[Int(item.itemInfo)]
            guard info.modelIndex == model, Self.length(item.origin - origin) < 30 else { continue }
            goals.levelItems[index].entity = entity
            if origin != item.origin {
                goals.levelItems[index].origin = origin
                (goals.levelItems[index].goalArea, goals.levelItems[index].goalOrigin) =
                    navigation.bestReachableArea(at: origin, mins: info.mins, maxs: info.maxs, engine: world)
            }
            return true
        }
        return false
    }

    /// Returns a vector's length as id's `VectorLength` computes it: the sum of squares in float, its square root
    /// in double.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: The length.
    static func length(_ vector: Vector3) -> Float {
        Float(Double(vector.x * vector.x + vector.y * vector.y + vector.z * vector.z).squareRoot())
    }
}
