// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Server

/// A host without system calls.
final class SilentHost: SystemCallHandler {
    /// Refuses a system call.
    ///
    /// - Parameters:
    ///   - number: Which call it is.
    ///   - arguments: The call's arguments.
    ///   - machine: The machine that waits.
    /// - Returns: Never.
    /// - Throws: `VMError.Reason.unknownSystemCall`.
    func perform(
        _ number: Int32, _ arguments: SystemCallArguments, in machine: inout VirtualMachine
    ) throws(VMError.Reason) -> Int32 { throw .unknownSystemCall(number) }
}

/// Tests the server's view of the entities in a game module's memory (A7.2).
@Suite("Shared entities")
struct SharedEntityTests {
    /// Returns a machine with empty memory and a program that does nothing.
    ///
    /// - Returns: The machine.
    /// - Throws: The decoder's error.
    private static func machine() throws -> VirtualMachine {
        var assembler = QVMAssembler()
        assembler.add(3, 8)
        assembler.add(4, 8)
        let program = try QVMProgram(contents: assembler.contents, file: "vm/test.qvm")
        return VirtualMachine(program: program, name: "test", handler: SilentHost())
    }

    @Test("Every field is at the place where id's compiler puts it")
    func layout() throws {
        var machine = try Self.machine()
        let entities = GameStateLayout(entityStart: 0x1000, entityStride: 800, entityCount: 8)
        let address = try machine.memory.entity(3, in: entities)
        #expect(address.rawValue == 0x1000 + 2400)
        for word in Int32(0)..<129 { machine.memory.writeInt32(word, at: address.rawValue + 4 * word) }
        for field in SharedEntityNumber.allCases {
            let value = machine.memory.number(field, at: address)
            #expect(value == field.place / 4)
        }
        for field in SharedEntityVector.allCases {
            let value = machine.memory.vector(field, at: address)
            #expect(Int32(bitPattern: value.x.bitPattern) == field.place / 4)
            #expect(Int32(bitPattern: value.z.bitPattern) == field.place / 4 + 2)
        }
        let state = machine.memory.entityState(at: address)
        let words = [
            state.number, state.entityType, state.entityFlags, state.position.kind, state.position.time,
            state.position.duration, state.rotation.kind, state.time, state.time2, state.otherEntity,
            state.otherEntity2, state.groundEntity, state.constantLight, state.loopSound, state.modelIndex,
            state.modelIndex2, state.clientNumber, state.frame, state.solid, state.event, state.eventParameter,
            state.powerups, state.weapon, state.legsAnimation, state.torsoAnimation, state.generic1,
        ]
        #expect(words == [0, 1, 2, 3, 4, 5, 12, 21, 22] + Array(35...51))
        let vectors = [
            state.position.base, state.position.delta, state.rotation.base, state.rotation.delta, state.origin,
            state.origin2, state.angles, state.angles2,
        ]
        #expect(vectors.map { $0.x.bitPattern } == [6, 9, 15, 18, 23, 26, 29, 32])
        #expect(vectors.map { $0.z.bitPattern } == [8, 11, 17, 20, 25, 28, 31, 34])
    }

    @Test("What the server writes is what it reads, and nothing beside it changes")
    func writing() throws {
        var machine = try Self.machine()
        let entities = GameStateLayout(entityStart: 0x1000, entityStride: 516, entityCount: 2)
        let address = try machine.memory.entity(1, in: entities)
        machine.memory.setVector(.worldMinimums, at: address, to: Vector3(-1, 2.5, 1e9))
        machine.memory.setNumber(.owner, at: address, to: -7)
        let vector = machine.memory.vector(.worldMinimums, at: address)
        let others = [
            machine.memory.number(.contents, at: address), machine.memory.readInt32(at: address.rawValue + 476),
            machine.memory.readInt32(at: address.rawValue + 516), machine.memory.number(.owner, at: address),
        ]
        #expect(vector == Vector3(-1, 2.5, 1e9))
        #expect(others == [0, 0, 0, -7])
    }

    @Test(
        "An entity that isn't all inside the memory is refused",
        arguments: [
            (0x1000, 800, -1), (0x1000, 800, 1024), (0, 0, 0), (0x1000, -800, 100), (0x1000, Int32.max, 1023),
            (-4, 800, 0),
        ] as [(Int32, Int32, Int)])
    func outside(start: Int32, stride: Int32, number: Int) throws {
        let machine = try Self.machine()
        let entities = GameStateLayout(entityStart: start, entityStride: stride, entityCount: 1024)
        #expect(throws: GameStateError(place: start)) {
            _ = try machine.memory.entity(number, in: entities)
        }
    }

    @Test("An entity can end exactly where the memory does, and not four bytes later")
    func end() throws {
        let machine = try Self.machine()
        let last = Int32(machine.memory.size) - 516
        let fitting = GameStateLayout(entityStart: last, entityStride: 516, entityCount: 1)
        let address = try machine.memory.entity(0, in: fitting)
        #expect(address.rawValue == last)
        let tooFar = GameStateLayout(entityStart: last + 4, entityStride: 516, entityCount: 1)
        #expect(throws: GameStateError(place: last + 4)) {
            _ = try machine.memory.entity(0, in: tooFar)
        }
    }

    @Test(
        "A player's state is found by stride, up to the 64th client and the end of the memory",
        arguments: [(0, true), (63, true), (64, false), (-1, false)] as [(Int, Bool)])
    func players(client: Int, isFound: Bool) throws {
        let machine = try Self.machine()
        let players = GameStateLayout(playerStart: 0x1000, playerStride: 776)
        let address = try? machine.memory.player(client, in: players)
        #expect(address?.rawValue == (isFound ? 0x1000 + 776 * Int32(client) : nil))
        let last = Int32(machine.memory.size) - Int32(VMMemory.playerStateSize)
        let fitting = GameStateLayout(playerStart: last, playerStride: 0)
        #expect(try machine.memory.player(0, in: fitting).rawValue == last)
        let tooFar = GameStateLayout(playerStart: last + 4, playerStride: 0)
        #expect(throws: GameStateError(place: last + 4)) {
            _ = try machine.memory.player(0, in: tooFar)
        }
    }
}
