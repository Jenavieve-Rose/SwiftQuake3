// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/chars.h (`CHARACTERISTIC_*`)

/// A characteristic of a bot character, by its index in the character file (`CHARACTERISTIC_*`, `chars.h`).
///
/// A character file gives each index a number or text; the game reads them through the characteristic traps, a
/// number with bounds (``NativeGame/boundedCharacteristicFloat(_:_:minimum:maximum:)``) and text with
/// ``NativeGame/characteristicText(_:_:capacity:)``. The comment of each case says which kind it holds.
///
/// ```swift
/// let factor = try boundedCharacteristicFloat(character, .viewFactor, minimum: 0.01, maximum: 1)
/// ```
enum BotCharacteristic: Int32, Sendable, CaseIterable {
    /// The character's name, text (`CHARACTERISTIC_NAME`).
    case name = 0

    /// The gender, text: `male`, `female` or `it` (`CHARACTERISTIC_GENDER`).
    case gender = 1

    /// How well the bot moves in a fight, from 0 to 1 (`CHARACTERISTIC_ATTACK_SKILL`).
    case attackSkill = 2

    /// The weapon weight file, text (`CHARACTERISTIC_WEAPONWEIGHTS`).
    case weaponWeights = 3

    /// How fast the view turns towards an enemy, above 0 up to 1 (`CHARACTERISTIC_VIEW_FACTOR`).
    case viewFactor = 4

    /// The most the view turns in a second towards an enemy, in degrees, from 1 to 360 (`CHARACTERISTIC_VIEW_MAXCHANGE`).
    case viewMaximumChange = 5

    /// The time before the bot reacts to an enemy, in seconds, from 0 to 5 (`CHARACTERISTIC_REACTIONTIME`).
    case reactionTime = 6

    /// How accurately the bot aims, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY`).
    case aimAccuracy = 7

    /// How accurately the bot aims the machine gun, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_MACHINEGUN`).
    case aimAccuracyMachinegun = 8

    /// How accurately the bot aims the shotgun, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_SHOTGUN`).
    case aimAccuracyShotgun = 9

    /// How accurately the bot aims the rocket launcher, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_ROCKETLAUNCHER`).
    case aimAccuracyRocketLauncher = 10

    /// How accurately the bot aims the grenade launcher, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_GRENADELAUNCHER`).
    case aimAccuracyGrenadeLauncher = 11

    /// How accurately the bot aims the lightning gun, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_LIGHTNING`).
    case aimAccuracyLightning = 12

    /// How accurately the bot aims the plasma gun, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_PLASMAGUN`).
    case aimAccuracyPlasmaGun = 13

    /// How accurately the bot aims the railgun, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_RAILGUN`).
    case aimAccuracyRailgun = 14

    /// How accurately the bot aims the BFG10K, from 0 to 1 (`CHARACTERISTIC_AIM_ACCURACY_BFG10K`).
    case aimAccuracyBFG = 15

    /// How well the bot leads its aim, from 0 to 1 (`CHARACTERISTIC_AIM_SKILL`).
    case aimSkill = 16

    /// How well the bot leads the rocket launcher, from 0 to 1 (`CHARACTERISTIC_AIM_SKILL_ROCKETLAUNCHER`).
    case aimSkillRocketLauncher = 17

    /// How well the bot leads the grenade launcher, from 0 to 1 (`CHARACTERISTIC_AIM_SKILL_GRENADELAUNCHER`).
    case aimSkillGrenadeLauncher = 18

    /// How well the bot leads the plasma gun, from 0 to 1 (`CHARACTERISTIC_AIM_SKILL_PLASMAGUN`).
    case aimSkillPlasmaGun = 19

    /// How well the bot leads the BFG10K, from 0 to 1 (`CHARACTERISTIC_AIM_SKILL_BFG10K`).
    case aimSkillBFG = 20

    /// The chat file, text (`CHARACTERISTIC_CHAT_FILE`).
    case chatFile = 21

    /// The chat's name in the chat file, text (`CHARACTERISTIC_CHAT_NAME`).
    case chatName = 22

    /// How fast the bot types, in characters a minute, from 1 to 4000 (`CHARACTERISTIC_CHAT_CPM`).
    case chatCharactersPerMinute = 23

    /// How often the bot insults, from 0 to 1 (`CHARACTERISTIC_CHAT_INSULT`).
    case chatInsult = 24

    /// How often the bot chats about other things, from 0 to 1 (`CHARACTERISTIC_CHAT_MISC`).
    case chatMiscellaneous = 25

    /// How often the bot chats when a level starts or ends, from 0 to 1 (`CHARACTERISTIC_CHAT_STARTENDLEVEL`).
    case chatStartEndLevel = 26

    /// How often the bot chats when it enters or leaves, from 0 to 1 (`CHARACTERISTIC_CHAT_ENTEREXITGAME`).
    case chatEnterExitGame = 27

    /// How often the bot chats when it kills, from 0 to 1 (`CHARACTERISTIC_CHAT_KILL`).
    case chatKill = 28

    /// How often the bot chats when it dies, from 0 to 1 (`CHARACTERISTIC_CHAT_DEATH`).
    case chatDeath = 29

    /// How often the bot chats when its enemy kills itself, from 0 to 1 (`CHARACTERISTIC_CHAT_ENEMYSUICIDE`).
    case chatEnemySuicide = 30

    /// How often the bot chats when it is hit while chatting, from 0 to 1 (`CHARACTERISTIC_CHAT_HITTALKING`).
    case chatHitTalking = 31

    /// How often the bot chats when it is hit and lives, from 0 to 1 (`CHARACTERISTIC_CHAT_HITNODEATH`).
    case chatHitNoDeath = 32

    /// How often the bot chats when it hits without killing, from 0 to 1 (`CHARACTERISTIC_CHAT_HITNOKILL`).
    case chatHitNoKill = 33

    /// How often the bot chats at random, from 0 to 1 (`CHARACTERISTIC_CHAT_RANDOM`).
    case chatRandom = 34

    /// How often the bot replies, from 0 to 1 (`CHARACTERISTIC_CHAT_REPLY`).
    case chatReply = 35

    /// How often the bot crouches, from 0 to 1 (`CHARACTERISTIC_CROUCHER`).
    case croucher = 36

    /// How often the bot jumps, from 0 to 1 (`CHARACTERISTIC_JUMPER`).
    case jumper = 37

    /// How often the bot walks, from 0 to 1 (`CHARACTERISTIC_WALKER`).
    case walker = 48

    /// How often the bot jumps with a weapon, from 0 to 1 (`CHARACTERISTIC_WEAPONJUMPING`).
    case weaponJumping = 38

    /// How often the bot uses the grappling hook, from 0 to 1 (`CHARACTERISTIC_GRAPPLE_USER`).
    case grappleUser = 39

    /// The item weight file, text (`CHARACTERISTIC_ITEMWEIGHTS`).
    case itemWeights = 40

    /// How aggressive the bot is, from 0 to 1 (`CHARACTERISTIC_AGGRESSION`).
    case aggression = 41

    /// How much the bot cares for its life, from 0 to 1 (`CHARACTERISTIC_SELFPRESERVATION`).
    case selfPreservation = 42

    /// How much the bot wants revenge, from 0 to 1 (`CHARACTERISTIC_VENGEFULNESS`).
    case vengefulness = 43

    /// How often the bot camps, from 0 to 1 (`CHARACTERISTIC_CAMPER`).
    case camper = 44

    /// How much the bot goes for easy kills, from 0 to 1 (`CHARACTERISTIC_EASY_FRAGGER`).
    case easyFragger = 45

    /// How alert the bot is, from 0 to 1 (`CHARACTERISTIC_ALERTNESS`).
    case alertness = 46

    /// How much the bot pauses its fire, from 0 to 1 (`CHARACTERISTIC_FIRETHROTTLE`).
    case fireThrottle = 47
}
