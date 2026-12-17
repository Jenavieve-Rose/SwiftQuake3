// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: game/match.h (`MTCONTEXT_*`, `ST_*`, the match variables), game/be_ai_chat.h
// (`MAX_MESSAGE_SIZE`)

/// The codes the match templates of `match.c` give the team chats a bot understands (`match.h`).
///
/// `BotMatchMessage` (`ai_cmd.c`) looks a chat up with ``NativeGame/findBotMatch(_:contexts:)`` in the contexts of
/// ``Context``, then acts on the match's ``Kind``. The match's subtype is a set of ``Subtype`` flags that say which
/// optional parts the template had, and ``Variable`` names the slots of the template's variables, read with
/// ``NativeGame/botMatchVariable(_:_:capacity:)``.
///
/// ```swift
/// guard let match = try findBotMatch(message, contexts: TeamMessage.Context.orders.rawValue) else { return false }
/// let name = try botMatchVariable(match, TeamMessage.Variable.netName, capacity: TeamMessage.capacity)
/// ```
enum TeamMessage {
    /// The size of id's buffers for a chat and a match variable, with the terminating zero (`MAX_MESSAGE_SIZE`).
    static let capacity = 256

    /// The groups of match templates a lookup tries (`MTCONTEXT_*`).
    struct Context: OptionSet, Sendable, Hashable {
        /// The bits, as `match.c` writes them.
        let rawValue: UInt32

        /// Orders and questions of every game (`MTCONTEXT_MISC`).
        static let miscellaneous = Context(rawValue: 2)

        /// The first words of a team chat (`MTCONTEXT_INITIALTEAMCHAT`).
        static let initialTeamChat = Context(rawValue: 4)

        /// A length of time (`MTCONTEXT_TIME`).
        static let time = Context(rawValue: 8)

        /// A team mate, the speaker or someone else (`MTCONTEXT_TEAMMATE`).
        static let teammate = Context(rawValue: 16)

        /// Whom an order is for (`MTCONTEXT_ADDRESSEE`).
        static let addressee = Context(rawValue: 32)

        /// A list of places to patrol (`MTCONTEXT_PATROLKEYAREA`).
        static let patrolKeyArea = Context(rawValue: 64)

        /// A chat said to everyone, the team or one player (`MTCONTEXT_REPLYCHAT`).
        static let replyChat = Context(rawValue: 128)

        /// The flag announcements of capture the flag (`MTCONTEXT_CTF`).
        static let captureTheFlag = Context(rawValue: 256)

        /// The contexts `BotMatchMessage` tries.
        static let orders: Context = [.miscellaneous, .initialTeamChat, .captureTheFlag]
    }

    /// The optional parts a matched template had, a bit for each (`ST_*`).
    ///
    /// A task preference's subtype is one of ``defender``, ``attacker`` and ``roamer`` instead, compared whole.
    struct Subtype: OptionSet, Sendable, Hashable {
        /// The bits, as the match template writes them.
        let rawValue: Int32

        /// Near an item (`ST_NEARITEM`).
        static let nearItem = Subtype(rawValue: 1)

        /// Said to someone by name (`ST_ADDRESSED`).
        static let addressed = Subtype(rawValue: 2)

        /// A distance in metres (`ST_METER`).
        static let meter = Subtype(rawValue: 4)

        /// A distance in feet (`ST_FEET`).
        static let feet = Subtype(rawValue: 8)

        /// With a length of time (`ST_TIME`).
        static let time = Subtype(rawValue: 16)

        /// Here, where the speaker is (`ST_HERE`).
        static let here = Subtype(rawValue: 32)

        /// There, where the bot is (`ST_THERE`).
        static let there = Subtype(rawValue: 64)

        /// About the speaker (`ST_I`).
        static let speaker = Subtype(rawValue: 128)

        /// More key areas follow (`ST_MORE`).
        static let more = Subtype(rawValue: 256)

        /// Back to the first key area, a loop (`ST_BACK`).
        static let back = Subtype(rawValue: 512)

        /// Back the same way (`ST_REVERSE`).
        static let reverse = Subtype(rawValue: 1024)

        /// About someone other than the speaker (`ST_SOMEONE`).
        static let someone = Subtype(rawValue: 2048)

        /// A player got a flag (`ST_GOTFLAG`).
        static let gotFlag = Subtype(rawValue: 4096)

        /// A player captured a flag (`ST_CAPTUREDFLAG`).
        static let capturedFlag = Subtype(rawValue: 8192)

        /// A flag was returned (`ST_RETURNEDFLAG`).
        static let returnedFlag = Subtype(rawValue: 16384)

        /// Said to the team (`ST_TEAM`).
        static let team = Subtype(rawValue: 32768)

        /// A task preference of defending (`ST_DEFENDER`).
        static let defender = Subtype(rawValue: 1)

        /// A task preference of attacking (`ST_ATTACKER`).
        static let attacker = Subtype(rawValue: 2)

        /// A task preference of roaming (`ST_ROAMER`).
        static let roamer = Subtype(rawValue: 4)
    }

    /// The slots of a match's variables (the variable names of `match.h`).
    ///
    /// Several names share a slot; each template uses the one that fits it.
    enum Variable {
        /// The speaker's name (`NETNAME`).
        static let netName = 0

        /// The flag's colour (`FLAG`).
        static let flag = 1

        /// Whom the chat is for (`ADDRESSEE`).
        static let addressee = 2

        /// An item (`ITEM`).
        static let item = 3

        /// A team mate (`TEAMMATE`).
        static let teammate = 4

        /// A sub-team's name (`TEAMNAME`).
        static let teamName = 4

        /// An enemy (`ENEMY`).
        static let enemy = 4

        /// A key area (`KEYAREA`).
        static let keyArea = 5

        /// A position as three numbers (`POSITION`).
        static let position = 5

        /// A number (`NUMBER`).
        static let number = 5

        /// A length of time (`TIME`).
        static let time = 6

        /// A name (`NAME`).
        static let name = 6

        /// The rest of a list (`MORE`).
        static let more = 6
    }
}
