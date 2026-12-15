// SPDX-License-Identifier: GPL-2.0-or-later

/// The handles of the sounds the native `cgame` module loads for itself (the sounds of `cgMedia_t`, `cg_local.h`).
///
/// ``NativeClientGame`` fills them at `CG_Init` (`CG_RegisterSounds`, `cg_main.c`) and, for the weapon effects,
/// when a weapon is first seen (`CG_RegisterWeapon`, `cg_weapons.c`). A handle that was never loaded is 0. Each
/// comment names the `cgMedia_t` field.
///
/// ```swift
/// services.startLocalSound(media.sounds.talkSound, channel: SoundChannel.localSound.rawValue)
/// ```
struct MediaSounds: Sendable {
    /// The handle of the `sound/feedback/assist.wav` sound (`assistSound`).
    var assistSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_blue_returned.wav` sound (`blueFlagReturnedSound`).
    var blueFlagReturnedSound: Int32 = 0

    /// The handle of the `sound/feedback/blueleads.wav` sound (`blueLeadsSound`).
    var blueLeadsSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_blue_scores.wav` sound (`blueScoredSound`).
    var blueScoredSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagcapture_yourteam.wav` sound (`captureAwardSound`).
    var captureAwardSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagcapture_opponent.wav` sound (`captureOpponentSound`).
    var captureOpponentSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagcapture_yourteam.wav` sound (`captureYourTeamSound`).
    var captureYourTeamSound: Int32 = 0

    /// The handle of the `sound/feedback/one.wav` sound (`count1Sound`).
    var count1Sound: Int32 = 0

    /// The handle of the `sound/feedback/two.wav` sound (`count2Sound`).
    var count2Sound: Int32 = 0

    /// The handle of the `sound/feedback/three.wav` sound (`count3Sound`).
    var count3Sound: Int32 = 0

    /// The handle of the `sound/feedback/fight.wav` sound (`countFightSound`).
    var countFightSound: Int32 = 0

    /// The handle of the `sound/feedback/prepare.wav` sound (`countPrepareSound`).
    var countPrepareSound: Int32 = 0

    /// The handle of the `sound/feedback/defense.wav` sound (`defendSound`).
    var defendSound: Int32 = 0

    /// The handle of the `sound/feedback/denied.wav` sound (`deniedSound`).
    var deniedSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_enemy_1flag.wav` sound (`enemyTookTheFlagSound`).
    var enemyTookTheFlagSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_enemy_flag.wav` sound (`enemyTookYourFlagSound`).
    var enemyTookYourFlagSound: Int32 = 0

    /// The handle of the `sound/feedback/excellent.wav` sound (`excellentSound`).
    var excellentSound: Int32 = 0

    /// The handle of the `sound/feedback/5_minute.wav` sound (`fiveMinuteSound`).
    var fiveMinuteSound: Int32 = 0

    /// The handle of the `sound/items/flight.wav` sound (`flightSound`).
    var flightSound: Int32 = 0

    /// The handle of the `sound/player/gibimp1.wav` sound (`gibBounce1Sound`).
    var gibBounce1Sound: Int32 = 0

    /// The handle of the `sound/player/gibimp2.wav` sound (`gibBounce2Sound`).
    var gibBounce2Sound: Int32 = 0

    /// The handle of the `sound/player/gibimp3.wav` sound (`gibBounce3Sound`).
    var gibBounce3Sound: Int32 = 0

    /// The handle of the `sound/player/gibsplt1.wav` sound (`gibSound`).
    var gibSound: Int32 = 0

    /// The handle of the `sound/weapons/grenade/hgrenb1a.wav` sound (`hgrenb1aSound`).
    var grenadeBounce1Sound: Int32 = 0

    /// The handle of the `sound/weapons/grenade/hgrenb2a.wav` sound (`hgrenb2aSound`).
    var grenadeBounce2Sound: Int32 = 0

    /// The handle of the `sound/feedback/hit.wav` sound (`hitSound`).
    var hitSound: Int32 = 0

    /// The handle of the `sound/feedback/hit_teammate.wav` sound (`hitTeamSound`).
    var hitTeamSound: Int32 = 0

    /// The handle of the `sound/feedback/voc_holyshit.wav` sound (`holyShitSound`).
    var holyShitSound: Int32 = 0

    /// The handle of the `sound/feedback/humiliation.wav` sound (`humiliationSound`).
    var humiliationSound: Int32 = 0

    /// The handle of the `sound/feedback/impressive.wav` sound (`impressiveSound`).
    var impressiveSound: Int32 = 0

    /// The handle of the `sound/world/jumppad.wav` sound (`jumpPadSound`).
    var jumpPadSound: Int32 = 0

    /// The handle of the `sound/player/land1.wav` sound (`landSound`).
    var landSound: Int32 = 0

    /// The handle of the `sound/feedback/lostlead.wav` sound (`lostLeadSound`).
    var lostLeadSound: Int32 = 0

    /// The handle of the `sound/items/use_medkit.wav` sound (`medkitSound`).
    var medkitSound: Int32 = 0

    /// The handle of the `sound/items/n_health.wav` sound (`n_healthSound`).
    var megaHealthSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagreturn_opponent.wav` sound (`neutralFlagReturnedSound`).
    var neutralFlagReturnedSound: Int32 = 0

    /// The handle of the `sound/weapons/noammo.wav` sound (`noAmmoSound`).
    var noAmmoSound: Int32 = 0

    /// The handle of the `sound/feedback/1_frag.wav` sound (`oneFragSound`).
    var oneFragSound: Int32 = 0

    /// The handle of the `sound/feedback/1_minute.wav` sound (`oneMinuteSound`).
    var oneMinuteSound: Int32 = 0

    /// The handle of the `sound/items/protect3.wav` sound (`protectSound`).
    var protectSound: Int32 = 0

    /// The handle of the `sound/items/damage3.wav` sound (`quadSound`).
    var quadSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_red_returned.wav` sound (`redFlagReturnedSound`).
    var redFlagReturnedSound: Int32 = 0

    /// The handle of the `sound/feedback/redleads.wav` sound (`redLeadsSound`).
    var redLeadsSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_red_scores.wav` sound (`redScoredSound`).
    var redScoredSound: Int32 = 0

    /// The handle of the `sound/items/regen.wav` sound (`regenSound`).
    var regenSound: Int32 = 0

    /// The handle of the `sound/items/respawn1.wav` sound (`respawnSound`).
    var respawnSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagreturn_opponent.wav` sound (`returnOpponentSound`).
    var returnOpponentSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagreturn_yourteam.wav` sound (`returnYourTeamSound`).
    var returnYourTeamSound: Int32 = 0

    /// The handle of the `sound/weapons/change.wav` sound (`selectSound`).
    var selectSound: Int32 = 0

    /// The handle of the `sound/weapons/lightning/lg_hit.wav` sound (`sfx_lghit1`).
    var lightningHit1Sound: Int32 = 0

    /// The handle of the `sound/weapons/lightning/lg_hit2.wav` sound (`sfx_lghit2`).
    var lightningHit2Sound: Int32 = 0

    /// The handle of the `sound/weapons/lightning/lg_hit3.wav` sound (`sfx_lghit3`).
    var lightningHit3Sound: Int32 = 0

    /// The handle of the `sound/weapons/plasma/plasmx1a.wav` sound (`sfx_plasmaexp`).
    var plasmaExplosionSound: Int32 = 0

    /// The handle of the `sound/weapons/railgun/railgf1a.wav` sound (`sfx_railg`).
    var railgunFireSound: Int32 = 0

    /// The handle of the `sound/weapons/machinegun/ric1.wav` sound (`sfx_ric1`).
    var ricochet1Sound: Int32 = 0

    /// The handle of the `sound/weapons/machinegun/ric2.wav` sound (`sfx_ric2`).
    var ricochet2Sound: Int32 = 0

    /// The handle of the `sound/weapons/machinegun/ric3.wav` sound (`sfx_ric3`).
    var ricochet3Sound: Int32 = 0

    /// The handle of the `sound/weapons/rocket/rocklx1a.wav` sound (`sfx_rockexp`).
    var rocketExplosionSound: Int32 = 0

    /// The handle of the `sound/feedback/sudden_death.wav` sound (`suddenDeathSound`).
    var suddenDeathSound: Int32 = 0

    /// The handle of the `sound/feedback/takenlead.wav` sound (`takenLeadSound`).
    var takenLeadSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagtaken_opponent.wav` sound (`takenOpponentSound`).
    var takenOpponentSound: Int32 = 0

    /// The handle of the `sound/teamplay/flagtaken_yourteam.wav` sound (`takenYourTeamSound`).
    var takenYourTeamSound: Int32 = 0

    /// The handle of the `sound/player/talk.wav` sound (`talkSound`).
    var talkSound: Int32 = 0

    /// The handle of the `sound/feedback/teamstied.wav` sound (`teamsTiedSound`).
    var teamsTiedSound: Int32 = 0

    /// The handle of the `sound/world/telein.wav` sound (`teleInSound`).
    var teleInSound: Int32 = 0

    /// The handle of the `sound/world/teleout.wav` sound (`teleOutSound`).
    var teleOutSound: Int32 = 0

    /// The handle of the `sound/feedback/3_frags.wav` sound (`threeFragSound`).
    var threeFragSound: Int32 = 0

    /// The handle of the `sound/feedback/tiedlead.wav` sound (`tiedLeadSound`).
    var tiedLeadSound: Int32 = 0

    /// The handle of the `sound/weapons/machinegun/buletby1.wav` sound (`tracerSound`).
    var tracerSound: Int32 = 0

    /// The handle of the `sound/feedback/2_frags.wav` sound (`twoFragSound`).
    var twoFragSound: Int32 = 0

    /// The handle of the `sound/items/use_nothing.wav` sound (`useNothingSound`).
    var useNothingSound: Int32 = 0

    /// The handle of the `sound/player/watr_in.wav` sound (`watrInSound`).
    var waterInSound: Int32 = 0

    /// The handle of the `sound/player/watr_out.wav` sound (`watrOutSound`).
    var waterOutSound: Int32 = 0

    /// The handle of the `sound/player/watr_un.wav` sound (`watrUnSound`).
    var waterUnderSound: Int32 = 0

    /// The handle of the `sound/items/wearoff.wav` sound (`wearOffSound`).
    var wearOffSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_you_flag.wav` sound (`youHaveFlagSound`).
    var youHaveFlagSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_team_flag.wav` sound (`yourTeamTookEnemyFlagSound`).
    var yourTeamTookEnemyFlagSound: Int32 = 0

    /// The handle of the `sound/teamplay/voc_team_1flag.wav` sound (`yourTeamTookTheFlagSound`).
    var yourTeamTookTheFlagSound: Int32 = 0

    /// The handle of the base-attack warning, which baseq3 never loads (`yourBaseIsUnderAttackSound`).
    var yourBaseIsUnderAttackSound: Int32 = 0

    /// The handles of the footsteps, four of each ``Footstep`` kind (`footsteps`).
    var footsteps = [[Int32]](repeating: [0, 0, 0, 0], count: Footstep.allCases.count)
}
