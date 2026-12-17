// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Testing

@testable import Quake3Game

/// Checks the pure parts of the bots' orders, team leaders and voice commands, chunk 14.9f.
///
/// The parts are from `ai_cmd.c`, `ai_team.c` and `ai_vcmd.c`: the codes of `match.h`, the lengths of time an
/// order may give, the shares of a team that capture the flag orders send, and how a voice chat's arguments are
/// split and looked up. The orders themselves need a game with bots and the bot library; the team scenarios of
/// T14.8 compare them with the bytecode's.
@Suite("Bot team orders")
struct BotTeamTests {
    @Test("The match codes are match.h's")
    func matchCodes() {
        #expect(TeamMessage.Context.orders.rawValue == 2 | 4 | 256)
        #expect(TeamMessage.Kind.help.rawValue == 3)
        #expect(TeamMessage.Kind.suicide.rawValue == 33)
        #expect(TeamMessage.Kind.forAWhile.rawValue == 109)
        #expect(TeamMessage.Kind.chatTell.rawValue == 202)
        #expect(TeamMessage.Kind.captureTheFlag.rawValue == 300)
        #expect(TeamMessage.Subtype.returnedFlag.rawValue == 16384)
        #expect(TeamMessage.Variable.keyArea == 5)
        #expect(TeamMessage.Variable.more == 6)
    }

    @Test("An order's length of time is minutes, seconds, a while, a long time or for ever")
    func orderDurations() {
        func duration(_ kind: TeamMessage.Kind, _ number: String = "") -> Float {
            NativeGame.orderDuration(kind.rawValue, number: number)
        }
        #expect(duration(.minutes, "2") == 120)
        #expect(duration(.minutes, "1.5") == 90)
        #expect(duration(.seconds, "45") == 45)
        #expect(duration(.forAWhile) == 600)
        #expect(duration(.forALongTime) == 1800)
        #expect(duration(.forever) == 100_000_000, "99,999,999 in single precision")
        #expect(duration(.seconds, "soon") == 0)
        #expect(duration(.name, "5") == 0)
    }

    @Test("A share of the team is rounded in single precision and capped")
    func teamShares() {
        #expect(NativeGame.teamShare(of: 4, 0.4, atMost: 4) == 2)
        #expect(NativeGame.teamShare(of: 5, 0.5, atMost: 5) == 3)
        #expect(NativeGame.teamShare(of: 5, 0.3, atMost: 3) == 2)
        #expect(NativeGame.teamShare(of: 10, 0.6, atMost: 6) == 6)
        #expect(NativeGame.teamShare(of: 16, 0.7, atMost: 6) == 6)
        #expect(NativeGame.teamShare(of: 4, 0.2, atMost: 2) == 1)
    }

    @Test("A voice chat's arguments are three numbers and a name with its trailing spaces")
    func voiceChatArguments() {
        let plain = NativeGame.voiceChatArguments("0 3 1 followme")
        #expect(plain.speaker == 3)
        #expect(plain.name == "followme")
        let spaced = NativeGame.voiceChatArguments("1   12\t2  getflag ")
        #expect(spaced.speaker == 12)
        #expect(spaced.name == "getflag ")
        let short = NativeGame.voiceChatArguments("0 7")
        #expect(short.speaker == 7)
        #expect(short.name.isEmpty)
    }

    @Test("Voice commands are found in id's table ignoring case, and only there")
    func voiceCommands() {
        #expect(VoiceCommand.allCases.count == 14)
        #expect(VoiceCommand.allCases.first == .getFlag)
        #expect(VoiceCommand(named: "FollowFlagCarrier") == .followFlagCarrier)
        #expect(VoiceCommand(named: "wantondefense") == .wantOnDefense)
        #expect(VoiceCommand(named: "getflag ") == nil)
        #expect(VoiceCommand(named: "taunt") == nil)
        #expect(VoiceCommand(named: "") == nil)
    }

    @Test("A bot names the items it is near in id's order")
    func landmarkItems() {
        #expect(NativeGame.landmarkItems.count == 17)
        #expect(NativeGame.landmarkItems.first == "Shotgun")
        #expect(NativeGame.landmarkItems.last == "Blue Flag")
    }
}
