// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: server/sv_game.c (`BOTLIB_EA_*`), botlib/be_ea.c

import Quake3BotLibrary
import Quake3Foundation
import Quake3VM

/// The bot library's elementary actions, which fill each bot's input during the game's think (`be_ea.c`).
extension GameBridge {
    /// Carries out one of the elementary actions.
    ///
    /// The actions that only change a bot's input change the library in place: they reach nothing else. The ones
    /// that talk run a command for the bot through the library's import, which reaches the module.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - words: Its words.
    ///   - machine: The module, which waits for the answer and which a bot's command reaches.
    /// - Returns: 0, as every elementary action answers.
    /// - Throws: `VMError.Reason` for an address outside the memory, and `EngineError` when a bot's command fails.
    func performActionCall(
        _ call: BotActionCall, _ words: BotCallArguments, in machine: inout VirtualMachine
    ) throws -> Int32 {
        let client = try words.integer(1, in: machine.memory)
        switch call {
        case .say:
            let text = try words.string(2, in: machine.memory)
            try speak(in: &machine) { actions, world in actions.say(client: client, text, in: world) }
        case .sayTeam:
            let text = try words.string(2, in: machine.memory)
            try speak(in: &machine) { actions, world in actions.sayTeam(client: client, text, in: world) }
        case .command:
            let text = try words.string(2, in: machine.memory)
            try speak(in: &machine) { actions, world in actions.command(client: client, text, in: world) }
        case .action:
            let bits = try words.integer(2, in: machine.memory)
            bots.library.actions.action(client: client, BotActions(rawValue: bits))
        case .selectWeapon:
            bots.library.actions.selectWeapon(client: client, try words.integer(2, in: machine.memory))
        case .move:
            let direction = try words.vector(2, in: machine.memory)
            let speed = try words.float(3, in: machine.memory)
            bots.library.actions.move(client: client, direction: direction, speed: speed)
        case .view:
            bots.library.actions.view(client: client, angles: try words.vector(2, in: machine.memory))
        case .endRegular:
            bots.library.actions.endRegular(client: client, thinkTime: try words.float(2, in: machine.memory))
        case .input:
            let thinkTime = try words.float(2, in: machine.memory)
            let address = try words.address(3, in: machine.memory)
            let input = bots.library.actions.input(of: client, thinkTime: thinkTime)
            try Self.write(input, at: address, in: &machine.memory)
        case .resetInput:
            bots.library.actions.resetInput(of: client)
        case .gesture, .talk, .attack, .use, .respawn, .crouch, .moveUp, .moveDown, .moveForward, .moveBack,
            .moveLeft, .moveRight, .jump, .delayedJump:
            performFlagAction(call, client: client)
        }
        return 0
    }

    /// Runs an action that talks, with the world as the library's import.
    ///
    /// The talking actions don't change the library, so they work on a copy of its actions, which costs nothing.
    ///
    /// - Parameters:
    ///   - machine: The module, which the bot's command reaches.
    ///   - body: The action, called once with the actions and the world.
    /// - Throws: `EngineError` when the bot's command fails.
    private func speak(
        in machine: inout VirtualMachine, _ body: (ElementaryActions, any BotLibraryImport) -> Void
    ) throws(EngineError) {
        let actions = bots.library.actions
        try withBotLibrary(in: &machine) { _, world throws(EngineError) in body(actions, world) }
    }

    /// Carries out one of the elementary actions that takes only the client.
    ///
    /// - Parameters:
    ///   - call: The action.
    ///   - client: The bot's client number.
    private func performFlagAction(_ call: BotActionCall, client: Int32) {
        switch call {
        case .gesture: bots.library.actions.gesture(client: client)
        case .talk: bots.library.actions.talk(client: client)
        case .attack: bots.library.actions.attack(client: client)
        case .use: bots.library.actions.use(client: client)
        case .respawn: bots.library.actions.respawn(client: client)
        case .crouch: bots.library.actions.crouch(client: client)
        case .moveUp: bots.library.actions.moveUp(client: client)
        case .moveDown: bots.library.actions.moveDown(client: client)
        case .moveForward: bots.library.actions.moveForward(client: client)
        case .moveBack: bots.library.actions.moveBack(client: client)
        case .moveLeft: bots.library.actions.moveLeft(client: client)
        case .moveRight: bots.library.actions.moveRight(client: client)
        case .jump: bots.library.actions.jump(client: client)
        case .delayedJump: bots.library.actions.delayedJump(client: client)
        case .say, .sayTeam, .command, .action, .selectWeapon, .move, .view, .endRegular, .input, .resetInput:
            break
        }
    }

    /// Writes a bot's input into the module's memory (`bot_input_t`, which `EA_GetInput` copies whole).
    ///
    /// - Parameters:
    ///   - input: The input.
    ///   - address: Where the structure starts.
    ///   - memory: The module's memory.
    /// - Throws: `VMError.Reason.invalidAddress` when it isn't all in the memory.
    static func write(_ input: BotInput, at address: VMAddress, in memory: inout VMMemory) throws(VMError.Reason) {
        // The fields in order fill `BotMemoryLayout.Input.size` bytes: four-byte fields with no padding.
        var writer = ByteWriter()
        writer.write(input.thinkTime)
        for index in 0..<3 { writer.write(input.direction[index]) }
        writer.write(input.speed)
        for index in 0..<3 { writer.write(input.viewAngles[index]) }
        writer.write(input.actions.rawValue)
        writer.write(input.weapon)
        try memory.writeBytes(writer.bytes, at: address)
    }
}
