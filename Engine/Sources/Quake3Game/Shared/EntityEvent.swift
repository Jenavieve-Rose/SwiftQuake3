// SPDX-License-Identifier: GPL-2.0-or-later

/// Something that happened to an entity, which clients turn into sounds and effects (`entity_event_t`,
/// `bg_public.h`).
///
/// The raw value is what `EntityState.event` and the slots of `PlayerState.events` hold, with two more bits
/// (``sequenceBits``) that change each time, so that the same event twice in a row is still seen. Its parameter
/// goes beside it. The order is id's, the numbers being on the wire.
///
/// ```swift
/// player.addPredictableEvent(.jump)
/// let event = EntityEvent(rawValue: state.event & ~EntityEvent.sequenceBits)
/// ```
public enum EntityEvent: Int32, CaseIterable, Sendable {
    /// No event (`EV_NONE`).
    case none

    /// A footstep (`EV_FOOTSTEP`).
    case footstep

    /// A footstep on metal (`EV_FOOTSTEP_METAL`).
    case metalFootstep

    /// A footstep in shallow water (`EV_FOOTSPLASH`).
    case footSplash

    /// A footstep wading in water (`EV_FOOTWADE`).
    case footWade

    /// A swimming stroke (`EV_SWIM`).
    case swim

    /// A step up of about 4 units (`EV_STEP_4`).
    case stepUp4

    /// A step up of about 8 units (`EV_STEP_8`).
    case stepUp8

    /// A step up of about 12 units (`EV_STEP_12`).
    case stepUp12

    /// A step up of about 16 units (`EV_STEP_16`).
    case stepUp16

    /// A landing from a short fall (`EV_FALL_SHORT`).
    case shortFall

    /// A landing from a fall that hurts (`EV_FALL_MEDIUM`).
    case mediumFall

    /// A landing from a long fall (`EV_FALL_FAR`).
    case farFall

    /// A jump pad throwing the player; its parameter is 0 for a low throw and 1 for a steep one (`EV_JUMP_PAD`).
    case jumpPad

    /// A jump (`EV_JUMP`).
    case jump

    /// Feet going into water (`EV_WATER_TOUCH`).
    case waterTouch

    /// Feet coming out of water (`EV_WATER_LEAVE`).
    case waterLeave

    /// The head going under water (`EV_WATER_UNDER`).
    case waterUnder

    /// The head coming out of water (`EV_WATER_CLEAR`).
    case waterClear

    /// An item picked up, which the player predicts (`EV_ITEM_PICKUP`).
    case itemPickup

    /// An item picked up that everyone hears, such as a powerup (`EV_GLOBAL_ITEM_PICKUP`).
    case globalItemPickup

    /// A weapon fired with no ammunition (`EV_NOAMMO`).
    case noAmmunition

    /// A weapon being put away for another (`EV_CHANGE_WEAPON`).
    case changeWeapon

    /// A weapon firing (`EV_FIRE_WEAPON`).
    case fireWeapon

    /// Item 0 used: the event of the holdable item whose tag is 0 (`EV_USE_ITEM0`).
    case useItem0

    /// Item 1 used: the event of the holdable item whose tag is 1 (`EV_USE_ITEM1`).
    case useItem1

    /// Item 2 used: the event of the holdable item whose tag is 2 (`EV_USE_ITEM2`).
    case useItem2

    /// Item 3 used: the event of the holdable item whose tag is 3 (`EV_USE_ITEM3`).
    case useItem3

    /// Item 4 used: the event of the holdable item whose tag is 4 (`EV_USE_ITEM4`).
    case useItem4

    /// Item 5 used: the event of the holdable item whose tag is 5 (`EV_USE_ITEM5`).
    case useItem5

    /// Item 6 used: the event of the holdable item whose tag is 6 (`EV_USE_ITEM6`).
    case useItem6

    /// Item 7 used: the event of the holdable item whose tag is 7 (`EV_USE_ITEM7`).
    case useItem7

    /// Item 8 used: the event of the holdable item whose tag is 8 (`EV_USE_ITEM8`).
    case useItem8

    /// Item 9 used: the event of the holdable item whose tag is 9 (`EV_USE_ITEM9`).
    case useItem9

    /// Item 10 used: the event of the holdable item whose tag is 10 (`EV_USE_ITEM10`).
    case useItem10

    /// Item 11 used: the event of the holdable item whose tag is 11 (`EV_USE_ITEM11`).
    case useItem11

    /// Item 12 used: the event of the holdable item whose tag is 12 (`EV_USE_ITEM12`).
    case useItem12

    /// Item 13 used: the event of the holdable item whose tag is 13 (`EV_USE_ITEM13`).
    case useItem13

    /// Item 14 used: the event of the holdable item whose tag is 14 (`EV_USE_ITEM14`).
    case useItem14

    /// Item 15 used: the event of the holdable item whose tag is 15 (`EV_USE_ITEM15`).
    case useItem15

    /// An item appearing again (`EV_ITEM_RESPAWN`).
    case itemRespawn

    /// An item vanishing (`EV_ITEM_POP`).
    case itemPop

    /// A player arriving through a teleporter (`EV_PLAYER_TELEPORT_IN`).
    case teleportIn

    /// A player leaving through a teleporter (`EV_PLAYER_TELEPORT_OUT`).
    case teleportOut

    /// A grenade bouncing; its parameter is the sound (`EV_GRENADE_BOUNCE`).
    case grenadeBounce

    /// A sound at the entity; its parameter is the sound (`EV_GENERAL_SOUND`).
    case generalSound

    /// A sound everyone hears at full volume (`EV_GLOBAL_SOUND`).
    case globalSound

    /// A team announcement everyone hears (`EV_GLOBAL_TEAM_SOUND`).
    case globalTeamSound

    /// A bullet hitting a body (`EV_BULLET_HIT_FLESH`).
    case bulletHitFlesh

    /// A bullet hitting a wall (`EV_BULLET_HIT_WALL`).
    case bulletHitWall

    /// A missile hitting a body (`EV_MISSILE_HIT`).
    case missileHit

    /// A missile hitting a wall (`EV_MISSILE_MISS`).
    case missileMiss

    /// A missile hitting a metal wall (`EV_MISSILE_MISS_METAL`).
    case missileMissMetal

    /// A railgun shot's trail (`EV_RAILTRAIL`).
    case railTrail

    /// A shotgun blast (`EV_SHOTGUN`).
    case shotgun

    /// A bullet; the other entity is the shooter (`EV_BULLET`).
    case bullet

    /// A player hurt (`EV_PAIN`).
    case pain

    /// A player dying, the first way (`EV_DEATH1`).
    case death1

    /// A player dying, the second way (`EV_DEATH2`).
    case death2

    /// A player dying, the third way (`EV_DEATH3`).
    case death3

    /// A death to be announced (`EV_OBITUARY`).
    case obituary

    /// The sound of quad damage (`EV_POWERUP_QUAD`).
    case quadSound

    /// The sound of the battle suit (`EV_POWERUP_BATTLESUIT`).
    case battleSuitSound

    /// The sound of regeneration (`EV_POWERUP_REGEN`).
    case regenerationSound

    /// A dead player torn apart (`EV_GIB_PLAYER`).
    case gibPlayer

    /// A score shown floating up (`EV_SCOREPLUM`).
    case scorePlum

    /// *Team Arena*'s proximity mine sticking (`EV_PROXIMITY_MINE_STICK`).
    case proximityMineStick

    /// *Team Arena*'s proximity mine going off (`EV_PROXIMITY_MINE_TRIGGER`).
    case proximityMineTrigger

    /// *Team Arena*'s kamikaze exploding (`EV_KAMIKAZE`).
    case kamikaze

    /// *Team Arena*'s obelisk exploding (`EV_OBELISKEXPLODE`).
    case obeliskExplode

    /// *Team Arena*'s obelisk hurt (`EV_OBELISKPAIN`).
    case obeliskPain

    /// A shot hitting an invulnerability sphere (`EV_INVUL_IMPACT`).
    case invulnerabilityImpact

    /// *Team Arena*'s invulnerability running out (`EV_JUICED`).
    case juiced

    /// A lightning bolt bouncing off an invulnerability sphere (`EV_LIGHTNINGBOLT`).
    case lightningBolt

    /// A line drawn for debugging (`EV_DEBUG_LINE`).
    case debugLine

    /// A looping sound stopped (`EV_STOPLOOPINGSOUND`).
    case stopLoopingSound

    /// A taunt (`EV_TAUNT`).
    case taunt

    /// *Team Arena*'s "yes" (`EV_TAUNT_YES`).
    case tauntYes

    /// *Team Arena*'s "no" (`EV_TAUNT_NO`).
    case tauntNo

    /// *Team Arena*'s "follow me" (`EV_TAUNT_FOLLOWME`).
    case tauntFollowMe

    /// *Team Arena*'s "get the flag" (`EV_TAUNT_GETFLAG`).
    case tauntGetFlag

    /// *Team Arena*'s "guard the base" (`EV_TAUNT_GUARDBASE`).
    case tauntGuardBase

    /// *Team Arena*'s "patrol" (`EV_TAUNT_PATROL`).
    case tauntPatrol

    /// The two bits above an event's number that count its sending (`EV_EVENT_BITS`).
    public static let sequenceBits: Int32 = 0x300

    /// How long an event stays to be seen after it happens, in milliseconds (`EVENT_VALID_MSEC`).
    public static let validMilliseconds: Int32 = 300
}
