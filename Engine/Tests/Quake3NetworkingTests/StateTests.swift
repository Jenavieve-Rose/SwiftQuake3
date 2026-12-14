// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@testable import Quake3Networking

/// Tests the states' tables and the parts of their messages that no capture covers.
@Suite("States in messages")
struct StateTests {
    @Test("The tables have the protocol's numbers of fields, each field once (A6.2)")
    func tables() {
        #expect(EntityState.fields.count == 51)
        #expect(PlayerState.fields.count == 48)
        #expect(UserCommand.fields.count == 8)
        // Setting one field through a table changes the state, and no two fields change the same thing.
        let entities = EntityState.fields.map { field in
            var entity = EntityState()
            field.set(1, in: &entity)
            return entity
        }
        for (index, entity) in entities.enumerated() {
            #expect(entity != EntityState())
            #expect(!entities[..<index].contains(entity))
        }
        let players = PlayerState.fields.map { field in
            var player = PlayerState()
            field.set(1, in: &player)
            return player
        }
        for (index, player) in players.enumerated() {
            #expect(player != PlayerState())
            #expect(!players[..<index].contains(player))
        }
    }

    @Test("Whole numbers from -4096 to 4095 have the short form, and nothing else does")
    func shortFloats() {
        for value in [-4096, -1, 0, 1, 4095] as [Float] { #expect(ShortFloat.encoded(value) == Int32(value) + 4096) }
        for value in [-4097, 4096, 0.5, .infinity, .nan, 1e30] as [Float] { #expect(ShortFloat.encoded(value) == nil) }
    }

    @Test("A message that claims more fields than a state has is refused", arguments: [49, 52, 255])
    func tooManyFields(count: Int) throws {
        var message = MessageWriter()
        // An entity starts with two bits: it is there, and it changed.
        if count > 51 {
            message.write(false)
            message.write(true)
        }
        message.write(UInt8(count))
        for _ in 0..<300 { message.write(false) }
        let bytes = try message.finished()
        var reader = MessageReader(bytes)
        if count > 51 {
            #expect(throws: MalformedDataError.self) { try reader.readEntity(number: 1, from: EntityState()) }
        } else {
            #expect(throws: MalformedDataError.self) { try reader.readPlayer(from: PlayerState()) }
        }
    }

    @Test("An entity that didn't change costs nothing unless it is forced")
    func unchangedEntity() throws {
        let entity = EntityState(number: 7)
        var message = MessageWriter()
        message.write(entity, from: entity)
        #expect(message.count == 0)
        message.write(entity, from: entity, isForced: true)
        var reader = MessageReader(try message.finished())
        #expect(try reader.readEntityNumber() == 7)
        #expect(try reader.readEntity(number: 7, from: entity) == entity)
    }

    @Test("An entity's number has to be 0 to 1023", arguments: [-1, 1024, .max, .min] as [Int32])
    func badEntityNumber(number: Int32) {
        var message = MessageWriter()
        message.write(EntityState(number: number), from: EntityState(), isForced: true)
        #expect(throws: MessageError.badEntityNumber(number)) { try message.finished() }
    }

    @Test("The key of commands is the same from a command as sent and as received")
    func commandKey() throws {
        let command = "cs 5 \"100% caf\u{E9}\""
        var message = MessageWriter()
        message.write(command)
        var reader = MessageReader(try message.finished())
        let received = reader.readText()
        #expect(received != command)
        #expect(
            UserCommand.key(checksumFeed: 5, acknowledgedMessage: 9, lastServerCommand: command)
                == UserCommand.key(checksumFeed: 5, acknowledgedMessage: 9, lastServerCommand: received))
        #expect(UserCommand.key(checksumFeed: 5, acknowledgedMessage: 9, lastServerCommand: "") == 12)
        // The 32nd byte still counts, and the 33rd doesn't.
        let keys = ["a", "b", "ac"].map { ending in
            UserCommand.key(
                checksumFeed: 5, acknowledgedMessage: 9,
                lastServerCommand: String(repeating: "x", count: 31) + ending)
        }
        #expect(keys[0] != keys[1])
        #expect(keys[0] == keys[2])
    }
}
