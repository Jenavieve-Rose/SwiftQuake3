// SPDX-License-Identifier: GPL-2.0-or-later

/// What the native `cgame` module's 2D screen keeps from frame to frame: scores, centre prints, rewards, the
/// warmup and the status bar's animations (the second half of `cg_t`, `cg_local.h`).
///
/// ``NativeClientGame`` clears it with ``ClientGameView`` at `CG_Init`. Server commands fill the scores and
/// centre prints; events push rewards and pickups; `CG_Draw2D` reads it all.
///
/// ```swift
/// screen.centrePrintTime = view.time
/// screen.centrePrint = "FIGHT!"
/// ```
struct ClientGameScreen: Sendable {
    /// The level time scores were last asked for (`scoresRequestTime`).
    var scoresRequestTime: Int32 = 0

    /// The number of rows in ``scores`` (`numScores`).
    var scoreCount: Int32 = 0

    /// The row of the scoreboard that is selected (`selectedScore`).
    var selectedScore: Int32 = 0

    /// The red team's and the blue team's scores (`teamScores`).
    var teamScores: [Int32] = [0, 0]

    /// The scoreboard's rows, in the server's order (`scores`).
    var scores = [ScoreRow](repeating: ScoreRow(), count: 64)

    /// A Boolean value that indicates whether the player holds the scores button (`showScores`).
    var isShowingScores = false

    /// A Boolean value that indicates whether the scoreboard was drawn last frame (`scoreBoardShowing`).
    var isScoreboardShowing = false

    /// The level time the scoreboard started fading (`scoreFadeTime`).
    var scoreFadeTime: Int32 = 0

    /// The name of whoever last killed the player (`killerName`).
    var killerName = ""

    /// The spectators' names, each followed by three spaces (`spectatorList`).
    var spectatorList = ""

    /// The length of ``spectatorList`` when the scroll last started (`spectatorLen`).
    var spectatorLength: Int32 = 0

    /// The width of ``spectatorList`` in pixels (`spectatorWidth`).
    var spectatorWidth: Float = 0

    /// The level time the spectators' scroll last moved (`spectatorTime`).
    var spectatorTime: Int32 = 0

    /// Where the spectators' scroll is drawn from (`spectatorPaintX`).
    var spectatorPaintX: Int32 = 0

    /// Where the scroll's second copy is drawn from (`spectatorPaintX2`).
    var spectatorPaintX2: Int32 = 0

    /// How far the scroll has moved through the text (`spectatorOffset`).
    var spectatorOffset: Int32 = 0

    /// The characters of the scroll drawn (`spectatorPaintLen`).
    var spectatorPaintLength: Int32 = 0

    /// The level time the centre print arrived (`centerPrintTime`).
    var centrePrintTime: Int32 = 0

    /// The width of the centre print's characters (`centerPrintCharWidth`).
    var centrePrintCharacterWidth: Int32 = 0

    /// The top of the centre print (`centerPrintY`).
    var centrePrintY: Int32 = 0

    /// The centre print's text, at most 1,023 bytes (`centerPrint`).
    var centrePrint = ""

    /// The number of lines in the centre print (`centerPrintLines`).
    var centrePrintLineCount: Int32 = 0

    /// The ammunition warning: 0 none, 1 low, 2 out (`lowAmmoWarning`).
    var lowAmmunitionWarning: Int32 = 0

    /// The level time of the player's last kill (`lastKillTime`).
    var lastKillTime: Int32 = 0

    /// The client under the crosshair (`crosshairClientNum`).
    var crosshairClientNumber: Int32 = 0

    /// The level time the crosshair was last on ``crosshairClientNumber`` (`crosshairClientTime`).
    var crosshairClientTime: Int32 = 0

    /// The powerup last picked up, for its sound (`powerupActive`).
    var powerupActive: Int32 = 0

    /// The level time of ``powerupActive`` (`powerupTime`).
    var powerupTime: Int32 = 0

    /// The level time the attacker's icon was last set (`attackerTime`).
    var attackerTime: Int32 = 0

    /// The level time of the last voice chat; unused by baseq3 (`voiceTime`).
    var voiceTime: Int32 = 0

    /// The number of rewards waiting to show, less one (`rewardStack`).
    var rewardStack: Int32 = 0

    /// The level time the top reward started showing (`rewardTime`).
    var rewardTime: Int32 = 0

    /// The counts of the waiting rewards (`rewardCount`).
    var rewardCounts = [Int32](repeating: 0, count: ClientGameScreen.rewardStackSize)

    /// The icons of the waiting rewards (`rewardShader`).
    var rewardShaders = [Int32](repeating: 0, count: ClientGameScreen.rewardStackSize)

    /// The sounds of the waiting rewards (`rewardSound`).
    var rewardSounds = [Int32](repeating: 0, count: ClientGameScreen.rewardStackSize)

    /// Where the next announcement goes in ``soundBuffer`` (`soundBufferIn`).
    var soundBufferIn: Int32 = 0

    /// Where the next announcement to play is in ``soundBuffer`` (`soundBufferOut`).
    var soundBufferOut: Int32 = 0

    /// The level time the next announcement may play (`soundTime`).
    var soundTime: Int32 = 0

    /// The announcements waiting to play, in a ring (`soundBuffer`).
    var soundBuffer = [Int32](repeating: 0, count: ClientGameScreen.soundBufferSize)

    /// The level time of the last voice chat; unused by baseq3 (`voiceChatTime`).
    var voiceChatTime: Int32 = 0

    /// Where the next voice chat goes; unused by baseq3 (`voiceChatBufferIn`).
    var voiceChatBufferIn: Int32 = 0

    /// Where the next voice chat to play is; unused by baseq3 (`voiceChatBufferOut`).
    var voiceChatBufferOut: Int32 = 0

    /// The server time the warmup ends, or -1 while waiting for players, or 0 (`warmup`).
    var warmup: Int32 = 0

    /// The warmup's seconds last announced, or -1 (`warmupCount`).
    var warmupCount: Int32 = 0

    /// The item last picked up (`itemPickup`).
    var itemPickup: Int32 = 0

    /// The level time of the pickup (`itemPickupTime`).
    var itemPickupTime: Int32 = 0

    /// The level time the pickup's icon started fading in (`itemPickupBlendTime`).
    var itemPickupBlendTime: Int32 = 0

    /// The level time the weapon was last selected, for the weapon bar (`weaponSelectTime`).
    var weaponSelectTime: Int32 = 0

    /// The weapon's animation; unused by baseq3 (`weaponAnimation`).
    var weaponAnimation: Int32 = 0

    /// The level time of the weapon's animation; unused by baseq3 (`weaponAnimationTime`).
    var weaponAnimationTime: Int32 = 0

    /// The level time the player was last hurt, for the blood on the screen (`damageTime`).
    var damageTime: Float = 0

    /// Where the damage came from, from -1 (left) to 1 (right) (`damageX`).
    var damageX: Float = 0

    /// Where the damage came from, from -1 (below) to 1 (above) (`damageY`).
    var damageY: Float = 0

    /// How much damage, from 0 to 1 (`damageValue`).
    var damageValue: Float = 0

    /// The yaw of the status bar's head (`headYaw`).
    var headYaw: Float = 0

    /// The pitch the head turns to (`headEndPitch`).
    var headEndPitch: Float = 0

    /// The yaw the head turns to (`headEndYaw`).
    var headEndYaw: Float = 0

    /// The level time the head finishes turning (`headEndTime`).
    var headEndTime: Int32 = 0

    /// The pitch the head turns from (`headStartPitch`).
    var headStartPitch: Float = 0

    /// The yaw the head turns from (`headStartYaw`).
    var headStartYaw: Float = 0

    /// The level time the head started turning (`headStartTime`).
    var headStartTime: Int32 = 0

    /// The clients of the team overlay, in the server's order (`sortedTeamPlayers`, `cg_draw.c`).
    var sortedTeamPlayers = [Int32](repeating: 0, count: ClientGameScreen.teamOverlayCapacity)

    /// The number of clients in ``sortedTeamPlayers`` (`numSortedTeamPlayers`, `cg_draw.c`).
    var sortedTeamPlayerCount: Int32 = 0

    /// The samples behind the lagometer and the frame-rate counter (`lagometer` and the statics of `CG_DrawFPS`).
    var meters = ClientGameMeters()

    /// The most clients the team overlay lists (`TEAM_MAXOVERLAY`, `cg_local.h`).
    static let teamOverlayCapacity = 32

    /// The most rewards waiting to show (`MAX_REWARDSTACK`).
    static let rewardStackSize = 10

    /// The most announcements waiting to play (`MAX_SOUNDBUFFER`).
    static let soundBufferSize = 20
}

/// A row of the scoreboard, from a `scores` server command (`score_t`, `cg_local.h`).
///
/// ```swift
/// let row = screen.scores[0]
/// let name = level.clients[Int(row.client)].name
/// ```
struct ScoreRow: Sendable {
    /// The client the row is for (`client`).
    var client: Int32 = 0

    /// The score (`score`).
    var score: Int32 = 0

    /// The ping in milliseconds, or -1 while connecting (`ping`).
    var ping: Int32 = 0

    /// The minutes played (`time`).
    var time: Int32 = 0

    /// The row's flags; unused by baseq3 (`scoreFlags`).
    var scoreFlags: Int32 = 0

    /// The powerups as bits; unused by baseq3's scoreboard (`powerUps`).
    var powerups: Int32 = 0

    /// The percentage of shots that hit (`accuracy`).
    var accuracy: Int32 = 0

    /// The number of impressive awards (`impressiveCount`).
    var impressiveCount: Int32 = 0

    /// The number of excellent awards (`excellentCount`).
    var excellentCount: Int32 = 0

    /// The number of gauntlet awards (`guantletCount`).
    var gauntletCount: Int32 = 0

    /// The number of defence awards (`defendCount`).
    var defendCount: Int32 = 0

    /// The number of assist awards (`assistCount`).
    var assistCount: Int32 = 0

    /// The number of flag captures (`captures`).
    var captures: Int32 = 0

    /// A Boolean value that indicates whether the player was never killed (`perfect`).
    var isPerfect = false

    /// The player's team, as a `team_t` number (`team`).
    var team: Int32 = 0
}
