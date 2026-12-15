// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// What the native `cgame` module knows of a client slot: who plays there, how to draw them and what the
/// scoreboard says of them (`clientInfo_t`, `cg_local.h`).
///
/// ``NativeClientGame`` fills one from the slot's configuration string when it changes (`CG_NewClientInfo`,
/// `cg_players.c`), loading the player's models, skins and sounds, or taking them from another slot that uses
/// the same; score and team overlay commands update the numbers.
///
/// ```swift
/// let name = level.clients[Int(number)].name
/// ```
struct ClientInformation: Sendable {
    /// Whether the slot holds a player (`infoValid`).
    var isValid = false

    /// The player's name, colours included (`name`).
    var name = ""

    /// The player's team, as a `team_t` number (`team`).
    var team: Int32 = 0

    /// The bot's skill from 1 to 5, or 0 for a person (`botSkill`).
    var botSkill: Int32 = 0

    /// The rail trail's colour (`color1`).
    var colour1 = Vector3()

    /// The rail trail's spiral colour (`color2`).
    var colour2 = Vector3()

    /// The score, from the last `scores` command (`score`).
    var score: Int32 = 0

    /// The player's place, as a location's number, for the team overlay (`location`).
    var location: Int32 = 0

    /// The health a team mate has (`health`).
    var health: Int32 = 0

    /// The armour a team mate has (`armor`).
    var armour: Int32 = 0

    /// The weapon a team mate holds (`curWeapon`).
    var currentWeapon: Int32 = 0

    /// The handicap: the most health the player has (`handicap`).
    var handicap: Int32 = 0

    /// The tournament wins (`wins`).
    var wins: Int32 = 0

    /// The tournament losses (`losses`).
    var losses: Int32 = 0

    /// The team task, in *Team Arena* (`teamTask`).
    var teamTask: Int32 = 0

    /// Whether the player leads the team (`teamLeader`).
    var isTeamLeader = false

    /// The player's powerups as bits, for the scoreboard and overlay (`powerups`).
    var powerups: Int32 = 0

    /// The level time the player last used a medkit (`medkitUsageTime`).
    var medkitUsageTime: Int32 = 0

    /// The level time the player's invulnerability started (`invulnerabilityStartTime`).
    var invulnerabilityStartTime: Int32 = 0

    /// The level time the player's invulnerability stopped (`invulnerabilityStopTime`).
    var invulnerabilityStopTime: Int32 = 0

    /// The level time of the player's last breath puff (`breathPuffTime`).
    var breathPuffTime: Int32 = 0

    /// The body model's name, such as `sarge` (`modelName`).
    var modelName = ""

    /// The body skin's name, such as `default` (`skinName`).
    var skinName = ""

    /// The head model's name, starting with `*` for a *Team Arena* head (`headModelName`).
    var headModelName = ""

    /// The head skin's name (`headSkinName`).
    var headSkinName = ""

    /// The red team's name as the player saw it (`redTeam`).
    var redTeam = ""

    /// The blue team's name as the player saw it (`blueTeam`).
    var blueTeam = ""

    /// Whether the player is drawn with another slot's models until the scoreboard shows (`deferred`).
    var isDeferred = false

    /// Whether the model has *Team Arena*'s extra animations (`newAnims`).
    var hasNewAnimations = false

    /// Whether the legs always face the torso's way (`fixedlegs`).
    var hasFixedLegs = false

    /// Whether the torso never turns from the legs (`fixedtorso`).
    var hasFixedTorso = false

    /// How far the head is moved in icons (`headOffset`).
    var headOffset = Vector3()

    /// The kind of footsteps the model makes (`footsteps`).
    var footsteps = Footstep.normal

    /// The model's gender, as a `gender_t` number: 0 male, 1 female, 2 neuter (`gender`).
    var gender: Int32 = 0

    /// The legs model's handle (`legsModel`).
    var legsModel: Int32 = 0

    /// The legs skin's handle (`legsSkin`).
    var legsSkin: Int32 = 0

    /// The torso model's handle (`torsoModel`).
    var torsoModel: Int32 = 0

    /// The torso skin's handle (`torsoSkin`).
    var torsoSkin: Int32 = 0

    /// The head model's handle (`headModel`).
    var headModel: Int32 = 0

    /// The head skin's handle (`headSkin`).
    var headSkin: Int32 = 0

    /// The icon of the model's head (`modelIcon`).
    var modelIcon: Int32 = 0

    /// The model's animations, by ``Animation`` number (`animations`).
    var animations = [AnimationRange](repeating: AnimationRange(), count: Int(Animation.flagStandToRun.rawValue) + 1)

    /// The handles of the player's own sounds, such as pain and death, in the order of `cg_customSoundNames`
    /// (`sounds`).
    var sounds = [Int32](repeating: 0, count: 32)
}

/// A model's animation: which frames it plays and how fast (`animation_t`, `bg_public.h`).
///
/// ``NativeClientGame`` reads them from a model's `animation.cfg`.
///
/// ```swift
/// let frame = range.firstFrame + elapsed / range.frameLerp % range.frameCount
/// ```
struct AnimationRange: Equatable, Sendable {
    /// The first frame (`firstFrame`).
    var firstFrame: Int32 = 0

    /// The number of frames (`numFrames`).
    var frameCount: Int32 = 0

    /// The number of frames at the end that repeat, or 0 to stop on the last (`loopFrames`).
    var loopFrameCount: Int32 = 0

    /// The milliseconds between frames (`frameLerp`).
    var frameLerp: Int32 = 0

    /// The milliseconds to move into the animation's first frame (`initialLerp`).
    var initialLerp: Int32 = 0

    /// Whether the frames play backwards (`reversed`).
    var isReversed = false

    /// Whether the frames play forwards then backwards (`flipflop`).
    var isFlipFlop = false
}
