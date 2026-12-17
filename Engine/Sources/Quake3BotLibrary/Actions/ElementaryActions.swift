// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ea.c

public import Quake3Foundation

/// The bots' elementary actions: one ``BotInput`` for each client, which the game's bot code fills during a think
/// and reads back (`be_ea.c`).
///
/// Setting the library up makes an input for each of the library's clients (`EA_Setup`); shutting it down throws
/// them away. An action names a bot by its client number; id's library didn't check the number and wrote outside
/// its inputs for a bad one, while here an action for a number without an input does nothing. The actions that talk
/// (``say(client:_:in:)`` and the others) don't touch the input: they run a command for the bot through the
/// library's import, as if the bot's client had sent it.
///
/// ```swift
/// var actions = ElementaryActions(clientCount: 64)
/// actions.moveForward(client: 3)
/// actions.jump(client: 3)
/// let input = actions.input(of: 3, thinkTime: 0.1)
/// actions.resetInput(of: 3)
/// ```
public struct ElementaryActions: Sendable {
    /// The most a bot's move speed can be, either way (`MAX_USERMOVE`).
    public static let maximumSpeed: Float = 400

    /// Each client's input, by client number (`botinputs`).
    public private(set) var inputs: [BotInput]

    /// Creates the inputs of a number of clients, each doing nothing (`EA_Setup`).
    ///
    /// - Parameter clientCount: The number of clients, the library's `maxclients`; none when it isn't positive.
    public init(clientCount: Int = 0) {
        inputs = [BotInput](repeating: BotInput(), count: max(clientCount, 0))
    }

    /// Changes one client's input, when the client has one.
    ///
    /// - Parameters:
    ///   - client: The client's number.
    ///   - change: The change, which gets the input.
    private mutating func change(_ client: Int32, _ change: (inout BotInput) -> Void) {
        guard inputs.indices.contains(Int(client)) else { return }
        change(&inputs[Int(client)])
    }

    /// Adds actions to a client's input.
    ///
    /// - Parameters:
    ///   - actions: The actions.
    ///   - client: The client's number.
    private mutating func add(_ actions: BotActions, to client: Int32) {
        change(client) { $0.actions.formUnion(actions) }
    }

    /// Makes a bot say something to everyone (`EA_Say`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - text: What it says.
    ///   - world: Where the command runs.
    public func say(client: Int32, _ text: String, in world: some BotLibraryImport) {
        world.clientCommand(client: client, "say \(text)")
    }

    /// Makes a bot say something to its team (`EA_SayTeam`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - text: What it says.
    ///   - world: Where the command runs.
    public func sayTeam(client: Int32, _ text: String, in world: some BotLibraryImport) {
        world.clientCommand(client: client, "say_team \(text)")
    }

    /// Makes a bot run a client command (`EA_Command`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - command: The command.
    ///   - world: Where the command runs.
    public func command(client: Int32, _ command: String, in world: some BotLibraryImport) {
        world.clientCommand(client: client, command)
    }

    /// Adds any actions to a bot's input, as their bits (`EA_Action`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - actions: The actions.
    public mutating func action(client: Int32, _ actions: BotActions) { add(actions, to: client) }

    /// Makes a bot gesture (`EA_Gesture`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func gesture(client: Int32) { add(.gesture, to: client) }

    /// Shows a bot's talk balloon (`EA_Talk`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func talk(client: Int32) { add(.talk, to: client) }

    /// Makes a bot fire (`EA_Attack`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func attack(client: Int32) { add(.attack, to: client) }

    /// Makes a bot use its item (`EA_Use`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func use(client: Int32) { add(.use, to: client) }

    /// Makes a dead bot come back (`EA_Respawn`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func respawn(client: Int32) { add(.respawn, to: client) }

    /// Makes a bot crouch (`EA_Crouch`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func crouch(client: Int32) { add(.crouch, to: client) }

    /// Makes a bot move up (`EA_MoveUp`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveUp(client: Int32) { add(.moveUp, to: client) }

    /// Makes a bot move down (`EA_MoveDown`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveDown(client: Int32) { add(.moveDown, to: client) }

    /// Makes a bot move forward (`EA_MoveForward`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveForward(client: Int32) { add(.moveForward, to: client) }

    /// Makes a bot move back (`EA_MoveBack`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveBack(client: Int32) { add(.moveBack, to: client) }

    /// Makes a bot move left (`EA_MoveLeft`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveLeft(client: Int32) { add(.moveLeft, to: client) }

    /// Makes a bot move right (`EA_MoveRight`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func moveRight(client: Int32) { add(.moveRight, to: client) }

    /// Makes a bot walk (`EA_Walk`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func walk(client: Int32) { add(.walk, to: client) }

    /// Chooses a bot's weapon (`EA_SelectWeapon`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - weapon: The weapon, a `WP_*` number.
    public mutating func selectWeapon(client: Int32, _ weapon: Int32) { change(client) { $0.weapon = weapon } }

    /// Makes a bot jump, unless it jumped on its last think (`EA_Jump`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func jump(client: Int32) {
        change(client) { input in
            if input.actions.contains(.jumpedLastFrame) {
                input.actions.remove(.jump)
            } else {
                input.actions.insert(.jump)
            }
        }
    }

    /// Makes a bot jump on its next think, unless it jumped on its last (`EA_DelayedJump`).
    ///
    /// - Parameter client: The bot's client number.
    public mutating func delayedJump(client: Int32) {
        change(client) { input in
            if input.actions.contains(.jumpedLastFrame) {
                input.actions.remove(.delayedJump)
            } else {
                input.actions.insert(.delayedJump)
            }
        }
    }

    /// Sets the way a bot moves (`EA_Move`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - direction: The direction.
    ///   - speed: The speed, cut to ±``maximumSpeed``.
    public mutating func move(client: Int32, direction: Vector3, speed: Float) {
        change(client) { input in
            input.direction = direction
            if speed > Self.maximumSpeed {
                input.speed = Self.maximumSpeed
            } else if speed < -Self.maximumSpeed {
                input.speed = -Self.maximumSpeed
            } else {
                input.speed = speed
            }
        }
    }

    /// Sets where a bot looks (`EA_View`).
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - angles: The angles in degrees: pitch, yaw and roll.
    public mutating func view(client: Int32, angles: Vector3) { change(client) { $0.viewAngles = angles } }

    /// Ends a bot's think (`EA_EndRegular`), which does nothing.
    ///
    /// id's library sent the input from here once; 1.32's body is commented out, and the game reads the input with
    /// ``input(of:thinkTime:)`` instead.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - thinkTime: The seconds since its last think.
    public func endRegular(client: Int32, thinkTime: Float) {}

    /// Returns a bot's input with its think time set (`EA_GetInput`).
    ///
    /// The think time stays in the input. A client without an input gets an empty one.
    ///
    /// - Parameters:
    ///   - client: The bot's client number.
    ///   - thinkTime: The seconds since its last think.
    /// - Returns: The input.
    public mutating func input(of client: Int32, thinkTime: Float) -> BotInput {
        change(client) { $0.thinkTime = thinkTime }
        return inputs.indices.contains(Int(client)) ? inputs[Int(client)] : BotInput()
    }

    /// Clears a bot's input for its next think, remembering whether it jumped (`EA_ResetInput`).
    ///
    /// The weapon and the view stay as they were.
    ///
    /// - Parameter client: The bot's client number.
    public mutating func resetInput(of client: Int32) {
        change(client) { input in
            input.actions.remove(.jumpedLastFrame)
            input.thinkTime = 0
            input.direction = Vector3()
            input.speed = 0
            let jumped = input.actions.contains(.jump)
            input.actions = jumped ? .jumpedLastFrame : []
        }
    }
}
