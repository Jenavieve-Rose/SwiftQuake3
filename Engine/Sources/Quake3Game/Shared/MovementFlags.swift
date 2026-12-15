// SPDX-License-Identifier: GPL-2.0-or-later

/// What is going on with a player's movement (`PMF_*`, `bg_public.h`).
///
/// A player state keeps the bits as the number `PlayerState.movementFlags`, read through
/// `PlayerState.flags`. Three of them start a timer in `PlayerState.movementTime` (``timers``); when it runs
/// out, movement clears all three.
///
/// ```swift
/// player.flags.insert(.jumpHeld)
/// if player.flags.contains(.ducked) { box.maximum.z = 16 }
/// ```
public struct MovementFlags: OptionSet, Sendable {
    /// The bits, as the game sends them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The player is crouching (`PMF_DUCKED`).
    public static let ducked = MovementFlags(rawValue: 1)

    /// Jump is held, so letting it go is needed before the next jump (`PMF_JUMP_HELD`).
    public static let jumpHeld = MovementFlags(rawValue: 2)

    /// The last jump was backwards, so the landing is too (`PMF_BACKWARDS_JUMP`).
    public static let backwardsJump = MovementFlags(rawValue: 8)

    /// The player is running backwards (`PMF_BACKWARDS_RUN`).
    public static let backwardsRun = MovementFlags(rawValue: 16)

    /// The timer is the wait after a hard landing before the next jump (`PMF_TIME_LAND`).
    public static let landing = MovementFlags(rawValue: 32)

    /// The timer is how long a knock back lasts, with no friction and only air control (`PMF_TIME_KNOCKBACK`).
    public static let knockback = MovementFlags(rawValue: 64)

    /// The timer is how long a jump out of water lasts (`PMF_TIME_WATERJUMP`).
    public static let waterJump = MovementFlags(rawValue: 256)

    /// The player has just appeared, and can't fire or jump until the buttons are let go (`PMF_RESPAWNED`).
    public static let respawned = MovementFlags(rawValue: 512)

    /// The button that uses an item is held (`PMF_USE_ITEM_HELD`).
    public static let useItemHeld = MovementFlags(rawValue: 1024)

    /// A grappling hook pulls the player (`PMF_GRAPPLE_PULL`).
    public static let grapplePull = MovementFlags(rawValue: 2048)

    /// The spectator follows another player (`PMF_FOLLOW`).
    public static let follow = MovementFlags(rawValue: 4096)

    /// The spectator looks at the scores (`PMF_SCOREBOARD`).
    public static let scoreboard = MovementFlags(rawValue: 8192)

    /// The invulnerability sphere is at its full size (`PMF_INVULEXPAND`).
    public static let invulnerabilityExpanded = MovementFlags(rawValue: 16384)

    /// The three flags that `PlayerState.movementTime` times (`PMF_ALL_TIMES`).
    public static let timers: MovementFlags = [.waterJump, .landing, .knockback]
}

/// Things shown about an entity (`EF_*`, `bg_public.h`).
///
/// They are `EntityState.entityFlags`, and a player's are `PlayerState.entityFlags`, read through
/// `PlayerState.effects`. Two names share a bit: ``playerEvent`` for players and ``bounce`` for missiles.
///
/// ```swift
/// player.effects.insert(.talking)
/// ```
public struct EntityFlags: OptionSet, Sendable {
    /// The bits, as the game sends them.
    public let rawValue: Int32

    /// Creates flags from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// The entity is dead, so no marker is drawn over it (`EF_DEAD`).
    public static let dead = EntityFlags(rawValue: 0x1)

    /// The origin jumped, so it isn't to be smoothed toward; toggled each time (`EF_TELEPORT_BIT`).
    public static let teleported = EntityFlags(rawValue: 0x4)

    /// The "excellent" award is shown (`EF_AWARD_EXCELLENT`).
    public static let excellentAward = EntityFlags(rawValue: 0x8)

    /// A player's event is an extra one (`EF_PLAYER_EVENT`).
    public static let playerEvent = EntityFlags(rawValue: 0x10)

    /// A missile bounces (`EF_BOUNCE`).
    public static let bounce = EntityFlags(rawValue: 0x10)

    /// A missile bounces at half speed (`EF_BOUNCE_HALF`).
    public static let bounceHalf = EntityFlags(rawValue: 0x20)

    /// The "gauntlet" award is shown (`EF_AWARD_GAUNTLET`).
    public static let gauntletAward = EntityFlags(rawValue: 0x40)

    /// The entity has no model, though it may have an event, as an item that hasn't appeared (`EF_NODRAW`).
    public static let hidden = EntityFlags(rawValue: 0x80)

    /// The player is firing, for the lightning gun's beam (`EF_FIRING`).
    public static let firing = EntityFlags(rawValue: 0x100)

    /// *Team Arena*'s kamikaze is carried (`EF_KAMIKAZE`).
    public static let kamikaze = EntityFlags(rawValue: 0x200)

    /// A mover has stopped, so it doesn't push (`EF_MOVER_STOP`).
    public static let moverStopped = EntityFlags(rawValue: 0x400)

    /// The capture award is shown (`EF_AWARD_CAP`).
    public static let captureAward = EntityFlags(rawValue: 0x800)

    /// The player is typing, so a talk balloon is drawn (`EF_TALK`).
    public static let talking = EntityFlags(rawValue: 0x1000)

    /// The player's connection is in trouble (`EF_CONNECTION`).
    public static let connectionTrouble = EntityFlags(rawValue: 0x2000)

    /// The player has voted (`EF_VOTED`).
    public static let voted = EntityFlags(rawValue: 0x4000)

    /// The "impressive" award is shown (`EF_AWARD_IMPRESSIVE`).
    public static let impressiveAward = EntityFlags(rawValue: 0x8000)

    /// The "defend" award is shown (`EF_AWARD_DEFEND`).
    public static let defendAward = EntityFlags(rawValue: 0x1_0000)

    /// The "assist" award is shown (`EF_AWARD_ASSIST`).
    public static let assistAward = EntityFlags(rawValue: 0x2_0000)

    /// The "denied" award is shown (`EF_AWARD_DENIED`).
    public static let deniedAward = EntityFlags(rawValue: 0x4_0000)

    /// The player has voted in a team vote (`EF_TEAMVOTED`).
    public static let teamVoted = EntityFlags(rawValue: 0x8_0000)
}

/// The buttons a command holds (`BUTTON_*`, `q_shared.h`).
///
/// They are `UserCommand.buttons`, read through `UserCommand.pressed`.
///
/// ```swift
/// if command.pressed.contains(.attack) { fire() }
/// ```
public struct CommandButtons: OptionSet, Sendable {
    /// The bits, as the client sends them.
    public let rawValue: Int32

    /// Creates buttons from their bits.
    ///
    /// - Parameter rawValue: The bits.
    public init(rawValue: Int32) { self.rawValue = rawValue }

    /// Fire (`BUTTON_ATTACK`).
    public static let attack = CommandButtons(rawValue: 1)

    /// Typing, which stops every other action and shows a balloon (`BUTTON_TALK`).
    public static let talk = CommandButtons(rawValue: 2)

    /// Use the item held (`BUTTON_USE_HOLDABLE`).
    public static let useHoldable = CommandButtons(rawValue: 4)

    /// Taunt (`BUTTON_GESTURE`).
    public static let gesture = CommandButtons(rawValue: 8)

    /// Walk instead of run (`BUTTON_WALKING`).
    public static let walking = CommandButtons(rawValue: 16)

    /// *Team Arena*'s "affirmative" order (`BUTTON_AFFIRMATIVE`).
    public static let affirmative = CommandButtons(rawValue: 32)

    /// *Team Arena*'s "negative" order (`BUTTON_NEGATIVE`).
    public static let negative = CommandButtons(rawValue: 64)

    /// *Team Arena*'s "get the flag" order (`BUTTON_GETFLAG`).
    public static let getFlag = CommandButtons(rawValue: 128)

    /// *Team Arena*'s "guard the base" order (`BUTTON_GUARDBASE`).
    public static let guardBase = CommandButtons(rawValue: 256)

    /// *Team Arena*'s "patrol" order (`BUTTON_PATROL`).
    public static let patrol = CommandButtons(rawValue: 512)

    /// *Team Arena*'s "follow me" order (`BUTTON_FOLLOWME`).
    public static let followMe = CommandButtons(rawValue: 1024)

    /// Any key at all (`BUTTON_ANY`).
    public static let any = CommandButtons(rawValue: 2048)
}
