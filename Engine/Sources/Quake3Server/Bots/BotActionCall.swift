// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/g_public.h (`BOTLIB_EA_*`), server/sv_game.c

/// The bot library's elementary actions from the game module: what each bot does in a think (`BOTLIB_EA_*`,
/// `g_public.h`).
///
/// The raw value is the system call's number. The bridge answers every one with the library's
/// ``ElementaryActions`` in ``GameBridge/performActionCall(_:_:in:)``.
///
/// ```swift
/// BotActionCall.move.signature  // "iaf"
/// ```
enum BotActionCall: Int32, CaseIterable, Sendable {
    /// Makes a bot say text to everyone (`BOTLIB_EA_SAY`): the client and the text.
    case say = 400

    /// Makes a bot say text to its team (`BOTLIB_EA_SAY_TEAM`): the client and the text.
    case sayTeam = 401

    /// Makes a bot run a client command (`BOTLIB_EA_COMMAND`): the client and the command.
    case command = 402

    /// Adds actions to a bot's input (`BOTLIB_EA_ACTION`): the client and the `ACTION_*` bits.
    case action = 403

    /// Makes a bot gesture (`BOTLIB_EA_GESTURE`): the client.
    case gesture = 404

    /// Shows a bot's talk balloon (`BOTLIB_EA_TALK`): the client.
    case talk = 405

    /// Makes a bot fire (`BOTLIB_EA_ATTACK`): the client.
    case attack = 406

    /// Makes a bot use its item (`BOTLIB_EA_USE`): the client.
    case use = 407

    /// Makes a dead bot come back (`BOTLIB_EA_RESPAWN`): the client.
    case respawn = 408

    /// Makes a bot crouch (`BOTLIB_EA_CROUCH`): the client.
    case crouch = 409

    /// Makes a bot move up (`BOTLIB_EA_MOVE_UP`): the client.
    case moveUp = 410

    /// Makes a bot move down (`BOTLIB_EA_MOVE_DOWN`): the client.
    case moveDown = 411

    /// Makes a bot move forward (`BOTLIB_EA_MOVE_FORWARD`): the client.
    case moveForward = 412

    /// Makes a bot move back (`BOTLIB_EA_MOVE_BACK`): the client.
    case moveBack = 413

    /// Makes a bot move left (`BOTLIB_EA_MOVE_LEFT`): the client.
    case moveLeft = 414

    /// Makes a bot move right (`BOTLIB_EA_MOVE_RIGHT`): the client.
    case moveRight = 415

    /// Chooses a bot's weapon (`BOTLIB_EA_SELECT_WEAPON`): the client and the weapon.
    case selectWeapon = 416

    /// Makes a bot jump (`BOTLIB_EA_JUMP`): the client.
    case jump = 417

    /// Makes a bot jump on its next think (`BOTLIB_EA_DELAYED_JUMP`): the client.
    case delayedJump = 418

    /// Sets the way a bot moves (`BOTLIB_EA_MOVE`): the client, the direction and the speed.
    case move = 419

    /// Sets where a bot looks (`BOTLIB_EA_VIEW`): the client and the angles.
    case view = 420

    /// Ends a bot's think (`BOTLIB_EA_END_REGULAR`): the client and the think time.
    case endRegular = 421

    /// Reads a bot's input (`BOTLIB_EA_GET_INPUT`): the client, the think time and the `bot_input_t`.
    case input = 422

    /// Clears a bot's input (`BOTLIB_EA_RESET_INPUT`): the client.
    case resetInput = 423

    /// The kinds of the call's argument words in order, as `SV_GameSystemCalls` (`sv_game.c`) reads them: `i` for
    /// `args[n]`, `f` for `VMF(n)` and `a` for `VMA(n)`.
    var signature: String {
        switch self {
        case .gesture, .talk, .attack, .use, .respawn, .crouch, .moveUp, .moveDown, .moveForward, .moveBack,
            .moveLeft, .moveRight, .jump, .delayedJump, .resetInput:
            "i"
        case .say, .sayTeam, .command, .view: "ia"
        case .move: "iaf"
        case .endRegular: "if"
        case .input: "ifa"
        case .action, .selectWeapon: "ii"
        }
    }
}
