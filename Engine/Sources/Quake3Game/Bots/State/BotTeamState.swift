// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/ai_main.h (the team goal, last goal, lead, leader, flag, formation, waypoint and patrol fields
// of `bot_state_t`)

import Quake3BotLibrary
import Quake3Foundation

/// A bot's team play: its long-term goal, who ordered it, whom it leads and follows, and the flags
/// (`bot_state_t`, `ai_main.h`).
///
/// ``BotState/team`` holds it. Team orders (14.9f) and the team AI set the goal fields, the deathmatch AI
/// (14.9b–d) follows them, and ``lastGoalDecisionMaker`` with the fields after it are what a restart keeps in the
/// bot's session text. Times are in seconds of ``BotAIState/floatTime``; player numbers are client numbers.
///
/// ```swift
/// bots.states[client].team.longTermGoal = .defendKeyArea
/// bots.states[client].team.goal = flagGoal
/// bots.states[client].team.goalTime = bots.floatTime + BotTimes.defendKeyArea
/// ```
struct BotTeamState: Sendable, Equatable {
    /// The long-term goal, or `nil` when the bot only roams (`ltgtype`).
    var longTermGoal: LongTermGoal?

    /// The team mate the goal is about (`teammate`).
    var teammate = 0

    /// The player who decided on the goal (`decisionmaker`).
    var decisionMaker = 0

    /// A Boolean value that indicates whether the bot was ordered to the goal (`ordered`).
    var isOrdered = false

    /// The time the bot was ordered (`order_time`).
    var orderTime: Float = 0

    /// The time the bot made its own decision, a whole number of seconds (`owndecision_time`).
    var ownDecisionTime: Int32 = 0

    /// The team goal (`teamgoal`).
    var goal = BotGoal()

    /// The goal on an alternative route to the team goal (`altroutegoal`).
    var alternativeRouteGoal = BotGoal()

    /// The time the bot reached the alternative route's goal (`reachedaltroutegoal_time`).
    var reachedAlternativeRouteGoalTime: Float = 0

    /// The time to tell team mates what the bot does (`teammessage_time`).
    var messageTime: Float = 0

    /// The time the team goal ends (`teamgoal_time`).
    var goalTime: Float = 0

    /// The last time the team mate was not visible (`teammatevisible_time`).
    var teammateVisibleTime: Float = 0

    /// What the bot prefers to do for the team (`teamtaskpreference`).
    var taskPreference = TeamTaskPreference()

    /// The player who decided on the last ordered goal (`lastgoal_decisionmaker`).
    var lastGoalDecisionMaker: Int32 = 0

    /// The last ordered goal (`lastgoal_ltgtype`).
    var lastGoalLongTermGoal: LongTermGoal?

    /// The team mate of the last ordered goal (`lastgoal_teammate`).
    var lastGoalTeammate: Int32 = 0

    /// The place of the last ordered goal (`lastgoal_teamgoal`).
    var lastGoal = BotGoal()

    /// The team mate the bot leads (`lead_teammate`).
    var leadTeammate = 0

    /// The goal the bot leads to (`lead_teamgoal`).
    var leadGoal = BotGoal()

    /// The time the bot stops leading (`lead_time`).
    var leadTime: Float = 0

    /// The last time the led team mate was visible (`leadvisible_time`).
    var leadVisibleTime: Float = 0

    /// The last time the bot sent the led team mate a message (`leadmessage_time`).
    var leadMessageTime: Float = 0

    /// The time the bot backs up towards the led team mate until (`leadbackup_time`).
    var leadBackupTime: Float = 0

    /// The team leader's name, at most ``BotState/nameCapacity`` − 1 bytes (`teamleader`).
    var leader = ""

    /// The time the bot asked who leads (`askteamleader_time`).
    var askLeaderTime: Float = 0

    /// The time the bot becomes the leader (`becometeamleader_time`).
    var becomeLeaderTime: Float = 0

    /// The time the leader gives orders (`teamgiveorders_time`).
    var giveOrdersTime: Float = 0

    /// The last time a flag was captured (`lastflagcapture_time`).
    var lastFlagCaptureTime: Float = 0

    /// The number of team mates (`numteammates`).
    var teammateCount: Int32 = 0

    /// The red flag: 0 at its base, 1 not (`redflagstatus`).
    var redFlagStatus: Int32 = 0

    /// The blue flag: 0 at its base, 1 not (`blueflagstatus`).
    var blueFlagStatus: Int32 = 0

    /// The neutral flag of one-flag capture the flag: 0 at its base, 1 the bot's team has it, 2 the enemy has it,
    /// 3 the enemy dropped it (`neutralflagstatus`).
    var neutralFlagStatus: Int32 = 0

    /// A Boolean value that indicates whether a flag's status changed (`flagstatuschanged`).
    var hasFlagStatusChanged = false

    /// A Boolean value that indicates whether the leader must give orders now (`forceorders`).
    var forceOrders = false

    /// The team mate who carries the enemy's flag (`flagcarrier`).
    var flagCarrier = 0

    /// How the leader plays capture the flag (`ctfstrategy`).
    var ctfStrategy = CTFStrategy()

    /// The name of the bot's sub-team (`subteam`).
    var subteam = ""

    /// The space between team mates in formation (`formation_dist`).
    var formationDistance: Float = 0

    /// The name of the team mate the bot keeps its place from (`formation_teammate`).
    var formationTeammate = ""

    /// The bot's angle from that team mate (`formation_angle`).
    var formationAngle: Float = 0

    /// The direction the formation moves in (`formation_dir`).
    var formationDirection = Vector3.zero

    /// The origin the bot keeps its place from (`formation_origin`).
    var formationOrigin = Vector3.zero

    /// The bot's place in the formation (`formation_goal`).
    var formationGoal = BotGoal()

    /// The places the bot was told to check, in order (`checkpoints`).
    var checkpoints: [BotWaypoint] = []

    /// The places the bot patrols, in order (`patrolpoints`).
    var patrolPoints: [BotWaypoint] = []

    /// The index in ``patrolPoints`` of the point the bot goes to, or `nil` for none (`curpatrolpoint`).
    var currentPatrolPoint: Int?

    /// How the bot walks its patrol points (`patrolflags`).
    var patrolFlags = PatrolFlags()
}
