// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking
import Quake3TestSupport
import Quake3VM
import Testing

@testable import Quake3Game
@testable import Quake3Server

/// Tests of the native module's helpers from `g_utils.c` that the room's frames don't reach (T7.9).
///
/// Each runs in a native server on the room, with the module's own state, and checks what id's C does.
@Suite("Native game utilities", .tags(.retailData), .enabled(if: RetailData.isAvailable))
struct NativeUtilityTests {
    @Test("Events count their sending in two bits, on the entity or on its player's state")
    func eventsCountTheirSending() throws {
        try Self.withRoom { game, output in
            let entity = try game.spawn()
            let event = EntityEvent.generalSound.rawValue
            var bits: [Int32] = []
            for parameter in Int32(1)...5 {
                game.addEvent(event, parameter: parameter, to: entity)
                bits.append(game.entities[entity].state.event & EntityEvent.sequenceBits)
                #expect(game.entities[entity].state.event & ~EntityEvent.sequenceBits == event)
                #expect(game.entities[entity].state.eventParameter == parameter)
            }
            #expect(bits == [0x100, 0x200, 0x300, 0, 0x100])
            game.entities[0].client = 0
            game.addEvent(event, parameter: 7, to: 0)
            game.addEvent(event, parameter: 8, to: 0)
            #expect(game.clients[0].playerState.externalEvent == event | 0x200)
            #expect(game.clients[0].playerState.externalEventParameter == 8)
            #expect(game.clients[0].playerState.externalEventTime == game.level.time)
            #expect(game.entities[0].state.event == 0)
            game.addEvent(0, parameter: 1, to: entity)
            #expect(output() == "G_AddEvent: zero event added for entity \(entity)\n")
        }
    }

    @Test("An editor's up and down yaws are straight up and down, and any other angles are their forward vector")
    func moveDirections() {
        var angles = Vector3(0, -1, 0)
        #expect(NativeGame.moveDirection(clearing: &angles) == Vector3(0, 0, 1))
        #expect(angles == .zero)
        angles = Vector3(0, -2, 0)
        #expect(NativeGame.moveDirection(clearing: &angles) == Vector3(0, 0, -1))
        angles = Vector3(30, 90, 0)
        #expect(NativeGame.moveDirection(clearing: &angles) == GameMath.directions(of: Vector3(30, 90, 0)).forward)
        #expect(angles == .zero)
    }

    @Test(
        "Shader remaps change in place without regard to case, stop at 128, and are written as the bytecode formats them"
    )
    func shaderRemaps() throws {
        try Self.withRoom { game, _ in
            game.addShaderRemap("textures/A", to: "textures/B", timeOffset: 1.5)
            game.addShaderRemap("TEXTURES/a", to: "textures/C", timeOffset: 2.25)
            game.addShaderRemap("x", to: "y", timeOffset: 0)
            let text = game.shaderStateText()
            // The bytecode's `vsprintf` (`bg_lib.c`) pads only the whole part to the width.
            #expect(text == "textures/A=textures/C:    2.25@x=y:    0.00@")
            for index in 0..<200 { game.addShaderRemap("s\(index)", to: "t", timeOffset: 0) }
            #expect(game.shaderRemaps.count == NativeGame.shaderRemapLimit)
        }
    }

    @Test("Targets are found without regard to case among entities in use, and one is picked with rand")
    func targets() throws {
        try Self.withRoom { game, output in
            let doors = try (0..<4).map { _ in try game.spawn() }
            for door in doors { game.entities[door].targetName = "door" }
            game.entities[doors[3]].targetName = "DOOR"
            try game.freeEntity(doors[1])
            let found = [nil, doors[0], doors[3]].map { game.find("Door", after: $0, in: \.targetName) }
            #expect(found == [doors[0], doors[2], nil])
            var random = game.random
            let expected = [doors[0], doors[2], doors[3]][Int(random.next() % 3)]
            let picked = [game.pickTarget(named: "door"), game.pickTarget(named: "gate"), game.pickTarget(named: nil)]
            #expect(picked == [expected, nil, nil])
            let randomAfter = game.random
            #expect(randomAfter == random)
            #expect(output() == "G_PickTarget: target gate not found\nG_PickTarget called with NULL targetname\n")
        }
    }

    @Test("Using targets remaps the entity's shader, and an entity that targets itself is warned about")
    func useTargets() throws {
        try Self.withRoom { game, output in
            let button = try game.spawn()
            game.entities[button].targetShaderName = "textures/a"
            game.entities[button].targetShaderNewName = "textures/b"
            game.entities[button].target = "self"
            game.entities[button].targetName = "SELF"
            try game.useTargets(of: button, activator: nil)
            try game.useTargets(of: nil, activator: nil)
            let text = game.shaderStateText()
            let shaderState = try game.services.configurationString(at: GameConfigurationStrings.shaderState)
            #expect(text.hasPrefix("textures/a=textures/b:"))
            #expect(shaderState == text)
            #expect(output() == "WARNING: Entity used itself.\n")
        }
    }

    @Test("Temporary entities are events at a place cut to whole units, linked, and sounds are such events")
    func temporaryEntities() throws {
        try Self.withRoom { game, _ in
            let wasFree = game.hasFreeEntity()
            #expect(!wasFree)
            let event = try game.spawnTemporaryEntity(at: Vector3(-1.7, 2.9, 3.5), event: .itemPickup)
            #expect(
                game.entities[event].state.entityType == EntityType.events.rawValue + EntityEvent.itemPickup.rawValue)
            #expect(game.entities[event].state.position.base == Vector3(-1, 2, 3))
            #expect(game.entities[event].shared.origin == Vector3(-1, 2, 3))
            #expect(game.entities[event].classname == "tempEntity")
            #expect(game.entities[event].freeAfterEvent)
            #expect(game.entities[event].eventTime == game.level.time)
            #expect(game.entities[event].shared.isLinked)
            try game.playSound(12, at: event)
            let sound = game.level.entityCount - 1
            #expect(
                game.entities[sound].state.entityType == EntityType.events.rawValue + EntityEvent.generalSound.rawValue)
            #expect(game.entities[sound].state.eventParameter == 12)
            try game.freeEntity(event)
            let isFree = game.hasFreeEntity()
            #expect(isFree)
            try game.killBox(of: sound)
        }
    }

    /// Runs a closure on the native module of a server that has spawned the room.
    ///
    /// - Parameter body: The closure. It takes the module and a function that returns, and forgets, what the
    ///   server has printed since the room spawned.
    /// - Throws: What the server or `body` throws, and an expectation's error when the module isn't native.
    static func withRoom(
        _ body: (inout NativeGame, () -> String) throws -> Void
    ) throws {
        let workspace = try TemporaryWorkspace()
        var server = try ModuleComparison.makeServer(.native, in: workspace)
        try server.spawn("room", frameTime: 0)
        _ = server.takeOutput()
        guard let loaded = server.game.take() else {
            Issue.record("The server has no game module")
            return
        }
        switch consume loaded {
        case .bytecode(let machine):
            server.game = .bytecode(machine)
            Issue.record("The server runs bytecode")
        case .native(var game):
            let bridge = server.bridge
            do {
                try body(&game) { bridge.takeOutput() }
                server.game = .native(game)
            } catch {
                server.game = .native(game)
                throw error
            }
        }
    }
}
