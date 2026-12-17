// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: ui/menudef.h (the `VOICECHAT_*` names bots send and obey), game/ai_vcmd.c (`voiceCommands`)

import Quake3Foundation

/// The names of the voice chats bots send and obey (`VOICECHAT_*`, `menudef.h`).
///
/// A voice chat is a word the game sends instead of text; Team Arena plays a recorded line for it. Bots send them
/// with ``NativeGame/voiceChat(_:to:_:)`` and obey the orders among them in ``NativeGame/voiceChatCommand(_:mode:_:)``.
///
/// ```swift
/// try voiceChatOnly(client, to: speaker, VoiceChat.yes)
/// ```
enum VoiceChat {
    /// Get the enemy flag (`VOICECHAT_GETFLAG`).
    static let getFlag = "getflag"

    /// Go on offence (`VOICECHAT_OFFENSE`).
    static let offense = "offense"

    /// Go on defence (`VOICECHAT_DEFEND`).
    static let defend = "defend"

    /// Defend the flag (`VOICECHAT_DEFENDFLAG`).
    static let defendFlag = "defendflag"

    /// Patrol, that is roam (`VOICECHAT_PATROL`).
    static let patrol = "patrol"

    /// Camp (`VOICECHAT_CAMP`).
    static let camp = "camp"

    /// Follow me (`VOICECHAT_FOLLOWME`).
    static let followMe = "followme"

    /// Return our flag (`VOICECHAT_RETURNFLAG`).
    static let returnFlag = "returnflag"

    /// Follow the flag carrier (`VOICECHAT_FOLLOWFLAGCARRIER`).
    static let followFlagCarrier = "followflagcarrier"

    /// Yes (`VOICECHAT_YES`).
    static let yes = "yes"

    /// I'm on patrol (`VOICECHAT_ONPATROL`).
    static let onPatrol = "onpatrol"

    /// I'm the leader (`VOICECHAT_STARTLEADER`).
    static let startLeader = "startleader"

    /// I resign the leadership (`VOICECHAT_STOPLEADER`).
    static let stopLeader = "stopleader"

    /// The question of who leads the team (`VOICECHAT_WHOISLEADER`).
    static let whoIsLeader = "whoisleader"

    /// I want to be on defence (`VOICECHAT_WANTONDEFENSE`).
    static let wantOnDefense = "wantondefense"

    /// I want to be on offence (`VOICECHAT_WANTONOFFENSE`).
    static let wantOnOffense = "wantonoffense"

    /// A taunt (`VOICECHAT_TAUNT`).
    static let taunt = "taunt"
}

/// A voice order a bot obeys, in the order of id's table (`voiceCommands`, `ai_vcmd.c`).
///
/// ``NativeGame/voiceChatCommand(_:mode:_:)`` compares a voice chat's name with each command's raw value, ignoring
/// case, and runs the first that matches.
///
/// ```swift
/// guard let command = VoiceCommand(named: name) else { return false }
/// ```
enum VoiceCommand: String, CaseIterable, Sendable {
    /// Get the enemy flag (`BotVoiceChat_GetFlag`).
    case getFlag = "getflag"

    /// Go on offence (`BotVoiceChat_Offense`).
    case offense = "offense"

    /// Defend the base (`BotVoiceChat_Defend`).
    case defend = "defend"

    /// Defend the flag (`BotVoiceChat_DefendFlag`).
    case defendFlag = "defendflag"

    /// Roam, dropping the bot's orders (`BotVoiceChat_Patrol`).
    case patrol = "patrol"

    /// Camp where the speaker is (`BotVoiceChat_Camp`).
    case camp = "camp"

    /// Follow the speaker (`BotVoiceChat_FollowMe`).
    case followMe = "followme"

    /// Follow the team's flag carrier (`BotVoiceChat_FollowFlagCarrier`).
    case followFlagCarrier = "followflagcarrier"

    /// Return the team's flag (`BotVoiceChat_ReturnFlag`).
    case returnFlag = "returnflag"

    /// The speaker leads the team (`BotVoiceChat_StartLeader`).
    case startLeader = "startleader"

    /// The speaker stops leading (`BotVoiceChat_StopLeader`).
    case stopLeader = "stopleader"

    /// Who leads the team? (`BotVoiceChat_WhoIsLeader`).
    case whoIsLeader = "whoisleader"

    /// The speaker wants to defend (`BotVoiceChat_WantOnDefense`).
    case wantOnDefense = "wantondefense"

    /// The speaker wants to attack (`BotVoiceChat_WantOnOffense`).
    case wantOnOffense = "wantonoffense"

    /// Returns the command a voice chat's name is, ignoring case, or `nil` when it is none.
    ///
    /// ```swift
    /// VoiceCommand(named: "FollowMe")  // .followMe
    /// ```
    ///
    /// - Parameter name: The voice chat's name.
    init?(named name: String) {
        guard let command = Self.allCases.first(where: { $0.rawValue.matchesIgnoringCase(name) }) else { return nil }
        self = command
    }
}
