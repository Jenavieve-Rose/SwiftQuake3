// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_def.h (`aas_settings_t`), botlib/be_aas_move.c (`AAS_InitSettings`)

public import Quake3Foundation

/// The physics and routing costs the area awareness system predicts and plans with (`aas_settings_t`,
/// `be_aas_def.h`).
///
/// id's library read them into the global `aassettings` from its library variables each time a map loaded
/// (`AAS_InitSettings`, called by `AAS_LoadMap`); here they are a value of ``AASWorld/settings`` that
/// ``init(variables:)`` reads. A variable that doesn't exist is made with id's default, as `LibVarValue` makes it.
/// The `phys_*` values drive movement prediction
/// (``AASWorld/predictClientMovement(entity:origin:presence:isOnGround:velocity:commandMove:commandFrames:maximumFrames:frameTime:stopEvents:stopArea:visualize:engine:)``),
/// the `rs_*` values are the extra travel times of reachabilities, in hundredths of a second.
///
/// ```swift
/// world.settings = AASSettings(variables: &variables)
/// let jump = world.settings.jumpVelocity  // 270
/// ```
public struct AASSettings: Sendable, Equatable {
    /// The direction gravity pulls in, always straight down (`phys_gravitydirection`).
    public var gravityDirection = Vector3(0, 0, -1)

    /// How quickly a player on the ground slows down (`phys_friction`, default 6).
    public var friction: Float = 6

    /// The speed below which friction acts as if the player went this fast, in units a second (`phys_stopspeed`, default 100).
    public var stopSpeed: Float = 100

    /// The pull of gravity, in units a second squared (`phys_gravity`, default 800).
    public var gravity: Float = 800

    /// How quickly a swimming player slows down (`phys_waterfriction`, default 1).
    public var waterFriction: Float = 1

    /// The pull of gravity in water, in units a second squared (`phys_watergravity`, default 400).
    public var waterGravity: Float = 400

    /// The fastest a player moves across, in units a second (`phys_maxvelocity`, default 320).
    public var maximumVelocity: Float = 320

    /// The fastest a player walks, in units a second (`phys_maxwalkvelocity`, default 320).
    public var maximumWalkVelocity: Float = 320

    /// The fastest a player moves crouching, in units a second (`phys_maxcrouchvelocity`, default 100).
    public var maximumCrouchVelocity: Float = 100

    /// The fastest a player swims, in units a second (`phys_maxswimvelocity`, default 150).
    public var maximumSwimVelocity: Float = 150

    /// How quickly a player on the ground speeds up (`phys_walkaccelerate`, default 10).
    public var walkAcceleration: Float = 10

    /// How quickly a player in the air speeds up (`phys_airaccelerate`, default 1).
    public var airAcceleration: Float = 1

    /// How quickly a swimming player speeds up (`phys_swimaccelerate`, default 4).
    public var swimAcceleration: Float = 4

    /// The highest step a player walks up, in units (`phys_maxstep`, default 19).
    public var maximumStep: Float = 19

    /// The least upward part of a floor's normal that a player can stand on (`phys_maxsteepness`, default 0.7).
    public var maximumSteepness: Float = 0.7

    /// The highest a player jumps out of water, in units (`phys_maxwaterjump`, default 18).
    public var maximumWaterJump: Float = 18

    /// The highest barrier a player jumps onto, in units (`phys_maxbarrier`, default 33).
    public var maximumBarrier: Float = 33

    /// The upward speed of a jump, in units a second (`phys_jumpvel`, default 270).
    public var jumpVelocity: Float = 270

    /// The change of speed that a fall hurts 5 points with (`phys_falldelta5`, default 40).
    public var fallDelta5: Float = 40

    /// The change of speed that a fall hurts 10 points with (`phys_falldelta10`, default 60).
    public var fallDelta10: Float = 60

    /// The routing cost of a jump out of water (`rs_waterjump`, default 400).
    public var waterJumpTime: Float = 400

    /// The routing cost of a teleporter (`rs_teleport`, default 50).
    public var teleportTime: Float = 50

    /// The routing cost of a jump onto a barrier (`rs_barrierjump`, default 100).
    public var barrierJumpTime: Float = 100

    /// The routing cost of starting to crouch (`rs_startcrouch`, default 300).
    public var startCrouchTime: Float = 300

    /// The routing cost of starting the grapple (`rs_startgrapple`, default 500).
    public var startGrappleTime: Float = 500

    /// The routing cost of walking off a ledge (`rs_startwalkoffledge`, default 70).
    public var startWalkOffLedgeTime: Float = 70

    /// The routing cost of a jump (`rs_startjump`, default 300).
    public var startJumpTime: Float = 300

    /// The routing cost of a rocket jump (`rs_rocketjump`, default 500).
    public var rocketJumpTime: Float = 500

    /// The routing cost of a BFG jump (`rs_bfgjump`, default 500).
    public var bfgJumpTime: Float = 500

    /// The routing cost of a jump pad (`rs_jumppad`, default 250).
    public var jumpPadTime: Float = 250

    /// The routing cost of a jump pad steered in the air (`rs_aircontrolledjumppad`, default 300).
    public var airControlledJumpPadTime: Float = 300

    /// The routing cost of riding a bobbing platform (`rs_funcbob`, default 300).
    public var funcBobTime: Float = 300

    /// The routing cost of riding an elevator (`rs_startelevator`, default 50).
    public var startElevatorTime: Float = 50

    /// The routing cost of a fall that hurts 5 points (`rs_falldamage5`, default 300).
    public var fallDamage5Time: Float = 300

    /// The routing cost of a fall that hurts 10 points (`rs_falldamage10`, default 500).
    public var fallDamage10Time: Float = 500

    /// The highest fall routes take, in units; 0 for any (`rs_maxfallheight`, default 0).
    public var maximumFallHeight: Float = 0

    /// The highest fall after a jump that routes take, in units (`rs_maxjumpfallheight`, default 450).
    public var maximumJumpFallHeight: Float = 450

    /// Creates the settings with id's defaults.
    public init() {}

    /// Creates the settings from the library's variables, making each that doesn't exist with id's default
    /// (`AAS_InitSettings`).
    ///
    /// The variables are read in id's order, so a new variable is added where id's library added it.
    ///
    /// ```swift
    /// world.settings = AASSettings(variables: &library.variables)
    /// ```
    ///
    /// - Parameter variables: The library's variables, which gain any that were missing.
    public init(variables: inout LibraryVariables) {
        friction = variables.value("phys_friction", default: "6")
        stopSpeed = variables.value("phys_stopspeed", default: "100")
        gravity = variables.value("phys_gravity", default: "800")
        waterFriction = variables.value("phys_waterfriction", default: "1")
        waterGravity = variables.value("phys_watergravity", default: "400")
        maximumVelocity = variables.value("phys_maxvelocity", default: "320")
        maximumWalkVelocity = variables.value("phys_maxwalkvelocity", default: "320")
        maximumCrouchVelocity = variables.value("phys_maxcrouchvelocity", default: "100")
        maximumSwimVelocity = variables.value("phys_maxswimvelocity", default: "150")
        walkAcceleration = variables.value("phys_walkaccelerate", default: "10")
        airAcceleration = variables.value("phys_airaccelerate", default: "1")
        swimAcceleration = variables.value("phys_swimaccelerate", default: "4")
        maximumStep = variables.value("phys_maxstep", default: "19")
        maximumSteepness = variables.value("phys_maxsteepness", default: "0.7")
        maximumWaterJump = variables.value("phys_maxwaterjump", default: "18")
        maximumBarrier = variables.value("phys_maxbarrier", default: "33")
        jumpVelocity = variables.value("phys_jumpvel", default: "270")
        fallDelta5 = variables.value("phys_falldelta5", default: "40")
        fallDelta10 = variables.value("phys_falldelta10", default: "60")
        waterJumpTime = variables.value("rs_waterjump", default: "400")
        teleportTime = variables.value("rs_teleport", default: "50")
        barrierJumpTime = variables.value("rs_barrierjump", default: "100")
        startCrouchTime = variables.value("rs_startcrouch", default: "300")
        startGrappleTime = variables.value("rs_startgrapple", default: "500")
        startWalkOffLedgeTime = variables.value("rs_startwalkoffledge", default: "70")
        startJumpTime = variables.value("rs_startjump", default: "300")
        rocketJumpTime = variables.value("rs_rocketjump", default: "500")
        bfgJumpTime = variables.value("rs_bfgjump", default: "500")
        jumpPadTime = variables.value("rs_jumppad", default: "250")
        airControlledJumpPadTime = variables.value("rs_aircontrolledjumppad", default: "300")
        funcBobTime = variables.value("rs_funcbob", default: "300")
        startElevatorTime = variables.value("rs_startelevator", default: "50")
        fallDamage5Time = variables.value("rs_falldamage5", default: "300")
        fallDamage10Time = variables.value("rs_falldamage10", default: "500")
        maximumFallHeight = variables.value("rs_maxfallheight", default: "0")
        maximumJumpFallHeight = variables.value("rs_maxjumpfallheight", default: "450")
    }
}
