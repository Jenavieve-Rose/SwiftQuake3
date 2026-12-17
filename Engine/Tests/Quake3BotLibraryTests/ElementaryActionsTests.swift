// SPDX-License-Identifier: GPL-2.0-or-later

import Quake3BotLibrary
import Quake3Foundation
import Testing

/// Tests of the bots' elementary actions against `be_ea.c`.
struct ElementaryActionsTests {
    @Test("Flag actions set id's ACTION_ bits")
    func flags() {
        var actions = ElementaryActions(clientCount: 4)
        actions.attack(client: 1)
        actions.use(client: 1)
        actions.respawn(client: 1)
        actions.moveUp(client: 1)
        actions.moveDown(client: 1)
        actions.moveForward(client: 1)
        actions.moveBack(client: 1)
        actions.moveLeft(client: 1)
        actions.moveRight(client: 1)
        actions.talk(client: 1)
        actions.gesture(client: 1)
        actions.walk(client: 1)
        actions.action(client: 1, BotActions(rawValue: 0x0010_0000))
        let input = actions.input(of: 1, thinkTime: 0)
        #expect(input.actions.rawValue == 0x001B_3B2B)
        #expect(actions.input(of: 0, thinkTime: 0) == BotInput())
    }

    @Test("Moves are cut to 400 either way, and views and weapons are kept")
    func moves() {
        var actions = ElementaryActions(clientCount: 2)
        actions.move(client: 0, direction: Vector3(1, 0, 0), speed: 900)
        #expect(actions.input(of: 0, thinkTime: 0).speed == 400)
        actions.move(client: 0, direction: Vector3(0, 1, 0), speed: -401)
        #expect(actions.input(of: 0, thinkTime: 0).speed == -400)
        actions.move(client: 0, direction: Vector3(0, 1, 0), speed: 120.5)
        actions.view(client: 0, angles: Vector3(10, 20, 0))
        actions.selectWeapon(client: 0, 5)
        let input = actions.input(of: 0, thinkTime: 0.1)
        #expect(input.speed == 120.5 && input.direction == Vector3(0, 1, 0))
        #expect(input.viewAngles == Vector3(10, 20, 0) && input.weapon == 5 && input.thinkTime == 0.1)
    }

    @Test("A jump isn't held over two thinks, and a reset keeps the view and the weapon")
    func jumps() {
        var actions = ElementaryActions(clientCount: 1)
        actions.jump(client: 0)
        actions.view(client: 0, angles: Vector3(0, 90, 0))
        actions.selectWeapon(client: 0, 3)
        #expect(actions.input(of: 0, thinkTime: 0).actions == .jump)
        actions.resetInput(of: 0)
        #expect(actions.inputs[0].actions == .jumpedLastFrame)
        actions.jump(client: 0)
        actions.delayedJump(client: 0)
        #expect(actions.inputs[0].actions == .jumpedLastFrame)
        actions.resetInput(of: 0)
        #expect(actions.inputs[0].actions.isEmpty)
        actions.delayedJump(client: 0)
        #expect(actions.inputs[0].actions == .delayedJump)
        #expect(actions.inputs[0].viewAngles == Vector3(0, 90, 0) && actions.inputs[0].weapon == 3)
    }

    @Test("Talking runs id's commands, and a client without an input is left alone")
    func talking() {
        var actions = ElementaryActions(clientCount: 2)
        let world = RecordingBotImport()
        actions.say(client: 1, "hello", in: world)
        actions.sayTeam(client: 1, "help", in: world)
        actions.command(client: 0, "vosay_team yes", in: world)
        #expect(world.commands.map(\.text) == ["say hello", "say_team help", "vosay_team yes"])
        #expect(world.commands.map(\.client) == [1, 1, 0])
        actions.attack(client: 7)
        actions.attack(client: -1)
        actions.endRegular(client: 1, thinkTime: 0.05)
        #expect(actions.inputs == [BotInput(), BotInput()])
        #expect(actions.input(of: 9, thinkTime: 1) == BotInput())
    }
}
