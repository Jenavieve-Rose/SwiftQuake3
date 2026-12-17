// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`SV_GameSystemCalls`, the `BOTLIB_AAS_*` cases), botlib/be_interface.c
// (`Export_BotLibSetup`'s `aas` table)

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

extension GameBridge {
    /// Answers one of the area awareness system's calls (`be_aas_*.c` through `SV_GameSystemCalls`).
    ///
    /// The calls reach ``BotLibrary/navigation``, the library's ``AASWorld``, as id's export table reaches the
    /// `AAS_*` functions: none checks that the library is set up. Results go into the module's memory field by
    /// field, as id's functions write them, leaving the rest of a structure as it was.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The call's result: a number, a float's bits, or a Boolean.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    func performNavigationCall(
        _ call: BotNavigationCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        switch call {
        case .isInitialized:
            return bots.library.isNavigationInitialized ? 1 : 0
        case .time:
            return Int32(bitPattern: bots.library.navigation.time.bitPattern)
        case .pointArea, .pointContents, .isSwimming, .pointReachabilityAreaIndex:
            // Only `AAS_PointReachabilityAreaIndex` accepts a null point; the others read it.
            let address =
                call == .pointReachabilityAreaIndex
                ? try words.optionalAddress(1, in: machine.memory) : try words.address(1, in: machine.memory)
            let point = try address.map { (address) throws(VMError.Reason) in try machine.memory.vector(at: address) }
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                Self.pointQuery(call, point, library: library, world: world)
            }
        case .areaReachability, .nextMapEntity:
            let number = try words.integer(1, in: machine.memory)
            if call == .nextMapEntity { return bots.library.navigation.bspEntities.next(after: number) }
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.reachabilityCount(ofArea: number, engine: world)
            }
        case .enableRoutingArea:
            let (area, enable) = (try words.integer(1, in: machine.memory), try words.integer(2, in: machine.memory))
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.enableRoutingArea(area, enable: enable, engine: world) ? 1 : 0
            }
        case .travelTime:
            let area = try words.integer(1, in: machine.memory)
            let origin = try words.vector(2, in: machine.memory)
            let goal = try words.integer(3, in: machine.memory)
            let flags = AASRouteFlags(rawValue: try words.integer(4, in: machine.memory))
            return try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.travelTime(fromArea: area, origin: origin, toArea: goal, flags: flags, engine: world)
            }
        case .boxAreas, .traceAreas:
            return try performAreaListCall(call, words, in: &machine)
        case .areaInformation, .entityInformation, .presenceBox:
            return try performInformationCall(call, words, in: &machine)
        case .mapEntityText, .mapEntityVector, .mapEntityFloat, .mapEntityInteger:
            return try performMapEntityCall(call, words, in: &machine)
        case .predictClientMovement, .alternativeRouteGoals, .predictRoute:
            return try performPredictionCall(call, words, in: &machine)
        }
    }

    /// Answers a call about one point.
    ///
    /// - Parameters:
    ///   - call: ``BotNavigationCall/pointArea``, ``BotNavigationCall/pointContents``,
    ///     ``BotNavigationCall/isSwimming`` or ``BotNavigationCall/pointReachabilityAreaIndex``.
    ///   - point: The point, `nil` for a null pointer, which only the last call accepts.
    ///   - library: The bot library.
    ///   - world: The library's world.
    /// - Returns: The area, the contents, 1 or 0, or the index.
    private static func pointQuery(
        _ call: BotNavigationCall, _ point: Vector3?, library: BotLibrary, world: some BotLibraryImport
    ) -> Int32 {
        let navigation = library.navigation
        switch call {
        case .pointReachabilityAreaIndex: return navigation.reachabilityAreaIndex(at: point, engine: world)
        case .pointArea: return navigation.areaNumber(at: point ?? .zero, engine: world)
        case .pointContents: return world.pointContents(at: point ?? .zero)
        default: return navigation.isSwimming(point ?? .zero, engine: world) ? 1 : 0
        }
    }

    /// Answers `AAS_BBoxAreas` and `AAS_TraceAreas`, which fill arrays of areas (and points).
    ///
    /// - Parameters:
    ///   - call: ``BotNavigationCall/boxAreas`` or ``BotNavigationCall/traceAreas``.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: The number of areas.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performAreaListCall(
        _ call: BotNavigationCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let (first, second) = (try words.vector(1, in: machine.memory), try words.vector(2, in: machine.memory))
        let areasAddress = try words.address(3, in: machine.memory)
        if call == .boxAreas {
            let maximum = Int(try words.integer(4, in: machine.memory))
            let areas = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.boxAreas(mins: first, maxs: second, maximum: maximum, engine: world)
            }
            try Self.write(integers: areas, at: areasAddress, in: &machine.memory)
            return Int32(areas.count)
        }
        let pointsAddress = try words.optionalAddress(4, in: machine.memory)
        let maximum = Int(try words.integer(5, in: machine.memory))
        let crossed = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.navigation.traceAreas(from: first, to: second, maximum: maximum, engine: world)
        }
        try Self.write(integers: crossed.map(\.area), at: areasAddress, in: &machine.memory)
        if let pointsAddress {
            for (index, entry) in crossed.enumerated() {
                try machine.memory.writeVector(
                    entry.point, at: VMAddress(rawValue: pointsAddress.rawValue + Int32(index) * 12))
            }
        }
        return Int32(crossed.count)
    }

    /// Answers `AAS_AreaInfo`, `AAS_EntityInfo` and `AAS_PresenceTypeBoundingBox`.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 or 0 for the area's information; 0 for the others.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performInformationCall(
        _ call: BotNavigationCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let number = try words.integer(1, in: machine.memory)
        let address = try words.address(2, in: machine.memory)
        switch call {
        case .areaInformation:
            let information = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.areaInfo(number, engine: world)
            }
            guard let information else { return 0 }
            var bytes = try BotStructureBytes(
                at: address, count: BotMemoryLayout.AreaInformation.size, in: machine.memory)
            bytes.store(information)
            try machine.memory.writeBytes(bytes.bytes, at: address)
            return 1
        case .entityInformation:
            let information = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.entityInfo(number, engine: world)
            }
            var bytes = BotStructureBytes(count: BotMemoryLayout.EntityInformation.size)
            bytes.store(information)
            try machine.memory.writeBytes(bytes.bytes, at: address)
            return 0
        default:
            let maximumAddress = try words.address(3, in: machine.memory)
            let box = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
                library.navigation.presenceBoundingBox(AASPresence(rawValue: number), engine: world)
            }
            try machine.memory.writeVector(box.mins, at: address)
            try machine.memory.writeVector(box.maxs, at: maximumAddress)
            return 0
        }
    }

    /// Answers the calls that read a key of one of the map's entities (`AAS_*ForBSPEpairKey`).
    ///
    /// Each clears its result first, as id's do: the text's first byte, the vector, the float or the integer.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: The call's arguments.
    ///   - machine: The game module.
    /// - Returns: 1 when the entity has the key; otherwise, 0.
    /// - Throws: `EngineError` from the library's world, and `VMError.Reason` for an argument out of the memory.
    private func performMapEntityCall(
        _ call: BotNavigationCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let entity = try words.integer(1, in: machine.memory)
        let key = try words.string(2, in: machine.memory)
        let address = try words.address(3, in: machine.memory)
        guard call == .mapEntityText else {
            let found = try withBotLibrary(in: &machine) { library, world throws(EngineError) -> [UInt8]? in
                let entities = library.navigation.bspEntities
                switch call {
                case .mapEntityVector:
                    return entities.vector(forKey: key, in: entity, engine: world).map(Self.bytes(of:))
                case .mapEntityFloat:
                    return entities.float(forKey: key, in: entity, engine: world).map {
                        Self.bytes(of: Int32(bitPattern: $0.bitPattern))
                    }
                default:
                    return entities.integer(forKey: key, in: entity, engine: world).map(Self.bytes(of:))
                }
            }
            let width = call == .mapEntityVector ? 12 : 4
            try machine.memory.writeBytes(found ?? Array(repeating: 0, count: width), at: address)
            return found == nil ? 0 : 1
        }
        let capacity = Int(try words.integer(4, in: machine.memory))
        let text = try withBotLibrary(in: &machine) { library, world throws(EngineError) in
            library.navigation.bspEntities.value(forKey: key, in: entity, capacity: capacity, engine: world)
        }
        try machine.memory.writeBytes([0], at: address)
        if let text { try machine.memory.writeString(text, at: address, capacity: capacity) }
        return text == nil ? 0 : 1
    }

    /// Writes integers one after another into the module's memory.
    ///
    /// - Parameters:
    ///   - values: The integers.
    ///   - address: Where the first goes.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason.invalidAddress` when they aren't all in the memory.
    static func write(integers values: [Int32], at address: VMAddress, in memory: inout VMMemory)
        throws(VMError.Reason)
    {
        guard !values.isEmpty else { return }
        try memory.writeBytes(values.flatMap(bytes(of:)), at: address)
    }

    /// Returns an integer's four bytes, least significant first.
    ///
    /// - Parameter value: The integer.
    /// - Returns: Its bytes.
    static func bytes(of value: Int32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    /// Returns a vector's twelve bytes, its three floats least significant byte first.
    ///
    /// - Parameter vector: The vector.
    /// - Returns: Its bytes.
    static func bytes(of vector: Vector3) -> [UInt8] {
        (0..<3).flatMap { bytes(of: Int32(bitPattern: vector[$0].bitPattern)) }
    }
}
