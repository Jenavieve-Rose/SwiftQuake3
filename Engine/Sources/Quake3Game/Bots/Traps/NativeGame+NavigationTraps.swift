// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_syscalls.c (`trap_AAS_Initialized`, `trap_AAS_Time` and the area and map-entity queries of
// `trap_AAS_*`)

import Quake3BotLibrary
import Quake3Foundation

extension NativeGame {
    /// Returns `true` if a map's areas are loaded and ready for bots; otherwise, `false` (`trap_AAS_Initialized`).
    ///
    /// - Returns: `true` once the library has loaded the map's areas; otherwise, `false`.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func isNavigationInitialized() throws(EngineError) -> Bool {
        try services.withBotLibrary(in: &self) { library, _ throws(EngineError) in library.isNavigationInitialized }
    }

    /// Returns the area awareness system's time, in seconds (`trap_AAS_Time`).
    ///
    /// - Returns: The time the library's last frame started at.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func navigationTime() throws(EngineError) -> Float {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.time
        }
    }

    /// Returns the area a point is in (`trap_AAS_PointAreaNum`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The area, or 0 for a point in solid.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func pointAreaNumber(_ point: Vector3) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.areaNumber(at: point, engine: world)
        }
    }

    /// Returns the areas a box touches (`trap_AAS_BBoxAreas`).
    ///
    /// - Parameters:
    ///   - minimums: The box's lowest corner in the world.
    ///   - maximums: The box's highest corner in the world.
    ///   - capacity: The most areas to return.
    /// - Returns: The areas.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func boxAreas(minimums: Vector3, maximums: Vector3, capacity: Int) throws(EngineError) -> [Int32] {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.boxAreas(mins: minimums, maxs: maximums, maximum: capacity, engine: world)
        }
    }

    /// Returns what an area is like: its contents, flags, presence, cluster and box (`trap_AAS_AreaInfo`).
    ///
    /// - Parameter area: The area.
    /// - Returns: The area's information, or `nil` for an area the loaded map doesn't have.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func areaInformation(_ area: Int32) throws(EngineError) -> AASAreaInfo? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.areaInfo(area, engine: world)
        }
    }

    /// Returns what the area awareness system knows of an entity (`trap_AAS_EntityInfo`).
    ///
    /// - Parameter entity: The entity's number.
    /// - Returns: The entity's information, not valid for an entity the library doesn't see.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func entityInformation(_ entity: Int) throws(EngineError) -> AASEntityInfo {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.entityInfo(Int32(entity), engine: world)
        }
    }

    /// Returns the box of a way of standing (`trap_AAS_PresenceTypeBoundingBox`).
    ///
    /// - Parameter presence: The way, a `PRESENCE_*` number.
    /// - Returns: The box's lowest and highest corners, from the player's origin.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func presenceBoundingBox(_ presence: Int32) throws(EngineError) -> (mins: Vector3, maxs: Vector3) {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.presenceBoundingBox(AASPresence(rawValue: presence), engine: world)
        }
    }

    /// Returns the areas a line passes through, and where it enters each (`trap_AAS_TraceAreas`).
    ///
    /// - Parameters:
    ///   - start: The line's start.
    ///   - end: The line's end.
    ///   - capacity: The most areas to return.
    /// - Returns: The areas in order, and the point where the line enters each.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func traceAreas(from start: Vector3, to end: Vector3, capacity: Int) throws(EngineError)
        -> (areas: [Int32], points: [Vector3])
    {
        let crossed = try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.traceAreas(from: start, to: end, maximum: capacity, engine: world)
        }
        return (crossed.map(\.area), crossed.map(\.point))
    }

    /// Returns the map's contents at a point, as the library sees them (`trap_AAS_PointContents`).
    ///
    /// - Parameter point: The point.
    /// - Returns: The `CONTENTS_*` bits.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func navigationPointContents(_ point: Vector3) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            world.pointContents(at: point)
        }
    }

    /// Returns the map entity after another in the map's text (`trap_AAS_NextBSPEntity`).
    ///
    /// - Parameter entity: The entity, or 0 for the first.
    /// - Returns: The next entity, or 0 after the last.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func nextMapEntity(after entity: Int32) throws(EngineError) -> Int32 {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.bspEntities.next(after: entity)
        }
    }

    /// Returns a map entity's value for a key, cut to a buffer (`trap_AAS_ValueForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - entity: The map entity.
    ///   - key: The key.
    ///   - capacity: The size of id's buffer, with its zero byte.
    /// - Returns: The value, or `nil` when the entity has no such key.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mapEntityValue(_ entity: Int32, key: String, capacity: Int) throws(EngineError) -> String? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.bspEntities.value(forKey: key, in: entity, capacity: capacity, engine: world)
        }
    }

    /// Returns a map entity's value for a key as a vector (`trap_AAS_VectorForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - entity: The map entity.
    ///   - key: The key.
    /// - Returns: The vector, or `nil` when the entity has no such key.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mapEntityVector(_ entity: Int32, key: String) throws(EngineError) -> Vector3? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.bspEntities.vector(forKey: key, in: entity, engine: world)
        }
    }

    /// Returns a map entity's value for a key as a number (`trap_AAS_FloatForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - entity: The map entity.
    ///   - key: The key.
    /// - Returns: The number, or `nil` when the entity has no such key.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mapEntityFloat(_ entity: Int32, key: String) throws(EngineError) -> Float? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.bspEntities.float(forKey: key, in: entity, engine: world)
        }
    }

    /// Returns a map entity's value for a key as a whole number (`trap_AAS_IntForBSPEpairKey`).
    ///
    /// - Parameters:
    ///   - entity: The map entity.
    ///   - key: The key.
    /// - Returns: The number, or `nil` when the entity has no such key.
    /// - Throws: `EngineError` when the library is already in use.
    mutating func mapEntityInteger(_ entity: Int32, key: String) throws(EngineError) -> Int32? {
        try services.withBotLibrary(in: &self) { library, world throws(EngineError) in
            library.navigation.bspEntities.integer(forKey: key, in: entity, engine: world)
        }
    }
}
