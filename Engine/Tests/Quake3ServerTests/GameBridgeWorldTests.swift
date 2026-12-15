// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Game
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// Tests of the game's system calls for the world, each made through bytecode in the made-up room (7.3).
///
/// The room goes from −512 to 512 in x and y and from 0 to 256 in z. Entity 5 is a box of 16 units to every
/// side at (0, 0, 64).
@Suite("Game bridge, world calls")
struct GameBridgeWorldTests {
    /// Where the tests put a trace's result.
    private static let result: Int32 = 0x3000

    /// Returns a harness whose module has located its entities, with entity 5 linked.
    ///
    /// - Returns: The harness.
    /// - Throws: The harness's error, or the bridge's when linking fails.
    private static func harnessWithBox() throws -> BridgeHarness {
        var harness = try BridgeHarness(workspace: TemporaryWorkspace())
        try harness.locateGameData()
        let entity = GameEntityHandle(rawValue: BridgeHarness.entity(5))
        harness.machine.memory.setNumber(.number, at: entity, to: 5)
        harness.machine.memory.setNumber(.owner, at: entity, to: ServerWorld.noEntity)
        harness.machine.memory.setNumber(.contents, at: entity, to: Int32(bitPattern: ContentFlags.body.rawValue))
        harness.machine.memory.setVector(.minimums, at: entity, to: Vector3(repeating: -16))
        harness.machine.memory.setVector(.maximums, at: entity, to: Vector3(repeating: 16))
        harness.machine.memory.setVector(.origin, at: entity, to: Vector3(0, 0, 64))
        // What clients are told, which point contents uses (`entityState_t.origin`).
        harness.machine.memory.setVector(.stateOrigin, at: entity, to: Vector3(0, 0, 64))
        try harness.call(.linkEntity, entity.rawValue)
        return harness
    }

    /// Writes vectors one after the other from 0x1000.
    ///
    /// - Parameters:
    ///   - vectors: The vectors.
    ///   - harness: The harness.
    /// - Returns: The address of each.
    /// - Throws: `VMError.Reason` when they don't fit.
    private static func write(_ vectors: [Vector3], in harness: inout BridgeHarness) throws -> [Int32] {
        try vectors.enumerated().map { index, vector in
            let address = 0x1000 + 12 * Int32(index)
            try harness.machine.memory.writeVector(vector, at: VMAddress(rawValue: address))
            return address
        }
    }

    @Test("Linking marks the entity and lists it in boxes; unlinking takes it away")
    func linking() throws {
        var harness = try Self.harnessWithBox()
        let entity = GameEntityHandle(rawValue: BridgeHarness.entity(5))
        #expect(harness.machine.memory.number(.isLinked, at: entity) == 1)
        let box = try Self.write([Vector3(-100, -100, 0), Vector3(100, 100, 100)], in: &harness)
        #expect(try harness.call(.entitiesInBox, box[0], box[1], 0x2000, 10) == 1)
        #expect(harness.machine.memory.readInt32(at: 0x2000) == 5)
        try harness.call(.unlinkEntity, entity.rawValue)
        #expect(harness.machine.memory.number(.isLinked, at: entity) == 0)
        #expect(try harness.call(.entitiesInBox, box[0], box[1], 0x2000, 10) == 0)
    }

    @Test("A trace stops at the entity and writes `trace_t`, its plane's type and sign bits included")
    func trace() throws {
        var harness = try Self.harnessWithBox()
        let ends = try Self.write([Vector3(-200, 0, 64), Vector3(200, 0, 64)], in: &harness)
        let mask = Int32(bitPattern: ContentFlags.body.rawValue)
        for call in [GameImport.trace, .traceCapsule] {
            try harness.call(call, Self.result, ends[0], 0, 0, ends[1], ServerWorld.noEntity, mask)
            #expect(harness.machine.memory.readInt32(at: Self.result) == 0)
            #expect(harness.machine.memory.readInt32(at: Self.result + 4) == 0)
            #expect(VMArithmetic.float(harness.machine.memory.readInt32(at: Self.result + 8)) < 0.5)
            #expect(try harness.machine.memory.vector(at: VMAddress(rawValue: Self.result + 24)) == Vector3(-1, 0, 0))
            #expect(VMArithmetic.float(harness.machine.memory.readInt32(at: Self.result + 36)) == 16)
            // id's type for a normal that isn't +1 on an axis; `Reference/DIFFERENCES.md` says why it may differ.
            #expect(harness.machine.memory.readUInt8(at: Self.result + 40) == 3)
            #expect(harness.machine.memory.readUInt8(at: Self.result + 41) == 1)
            #expect(harness.machine.memory.readInt32(at: Self.result + 48) == mask)
            #expect(harness.machine.memory.readInt32(at: Self.result + 52) == 5)
        }
        // Passing over the entity, the trace crosses the room.
        try harness.call(.trace, Self.result, ends[0], 0, 0, ends[1], 5, mask)
        #expect(VMArithmetic.float(harness.machine.memory.readInt32(at: Self.result + 8)) == 1)
        #expect(harness.machine.memory.readInt32(at: Self.result + 52) == ServerWorld.noEntity)
    }

    @Test("Contents and contact count the entity unless it is passed over")
    func contentsAndContact() throws {
        var harness = try Self.harnessWithBox()
        let body = Int32(bitPattern: ContentFlags.body.rawValue)
        let points = try Self.write(
            [
                Vector3(0, 0, 64), Vector3(10, 10, 60), Vector3(20, 20, 70), Vector3(100, 100, 60),
                Vector3(110, 110, 70),
            ],
            in: &harness)
        #expect(try harness.call(.pointContents, points[0], ServerWorld.noEntity) & body == body)
        #expect(try harness.call(.pointContents, points[0], 5) & body == 0)
        let entity = BridgeHarness.entity(5)
        #expect(try harness.call(.entityContact, points[1], points[2], entity) == 1)
        #expect(try harness.call(.entityContactCapsule, points[1], points[2], entity) == 1)
        #expect(try harness.call(.entityContact, points[3], points[4], entity) == 0)
    }

    @Test("Sight follows the map's clusters, and an entity in one area moves no portal")
    func sightAndPortals() throws {
        var harness = try Self.harnessWithBox()
        let places = [Vector3(0, 0, 64), Vector3(100, 100, 64), Vector3(-300, -300, 64), Vector3(1, 1, 64)]
        let points = try Self.write(places, in: &harness)
        guard let map = harness.bridge.world?.map else {
            Issue.record("The bridge has no map")
            return
        }
        let clusters = places.map { map.leafs[map.leafIndex(at: $0)].cluster }
        for (viewer, target) in [(0, 1), (0, 2), (2, 1), (0, 3)] {
            let expected: Int32 = map.canSee(clusters[target], from: clusters[viewer]) ? 1 : 0
            #expect(try harness.call(.isInPotentiallyVisibleSet, points[viewer], points[target]) == expected)
            #expect(
                try harness.call(.isInPotentiallyVisibleSetIgnoringPortals, points[viewer], points[target]) == expected)
        }
        #expect(try harness.call(.isInPotentiallyVisibleSet, points[0], points[3]) == 1)
        #expect(try harness.call(.areasConnected, 0, 0) == 1)
        try harness.call(.adjustAreaPortal, BridgeHarness.entity(5), 1)
    }

    @Test("Mistakes end the call: a name that isn't a part, an entity outside the memory, a world without a map")
    func mistakes() throws {
        var harness = try Self.harnessWithBox()
        let entity = BridgeHarness.entity(5)
        try harness.write("door", at: 0x2000)
        #expect(
            harness.failure(of: GameImport.setMapModel.rawValue, [entity, 0x2000])
                == .host(.drop("SV_SetBrushModel: door isn't a brush model")))
        let outside = Int32(harness.machine.memory.size) - 8
        guard case .invalidAddress = harness.failure(of: GameImport.linkEntity.rawValue, [outside]) else {
            Issue.record("An entity outside the memory was linked")
            return
        }
        harness.bridge.world = nil
        #expect(
            harness.failure(of: GameImport.linkEntity.rawValue, [entity]) == .host(.drop("The server has no map")))
    }
}
