// SPDX-License-Identifier: GPL-2.0-or-later
import Testing

@testable import Quake3Game

/// Checks the pure parts of the bots' chat (`ai_chat.c`, chunk 14.9e): the weapon each means of death names, the
/// random weapon, and the rankings.
///
/// The chats themselves need a game with bots and the chat library; T14.8's chat scenario compares them with
/// the bytecode's.
@Suite("Bot chat")
struct BotChatTests {
    /// The name `BotWeaponNameForMeansOfDeath` gives each base-game means of death, from `ai_chat.c`.
    static let weaponNames: [MethodOfDeath: String] = [
        .shotgun: "Shotgun", .gauntlet: "Gauntlet", .machineGun: "Machinegun", .grenade: "Grenade Launcher",
        .grenadeSplash: "Grenade Launcher", .rocket: "Rocket Launcher", .rocketSplash: "Rocket Launcher",
        .plasma: "Plasmagun", .plasmaSplash: "Plasmagun", .railgun: "Railgun", .lightning: "Lightning Gun",
        .bfg: "BFG10K", .bfgSplash: "BFG10K", .grapple: "Grapple",
    ]

    @Test("Each means of death names id's weapon")
    func weaponNamesMatchId() {
        for method in MethodOfDeath.allCases {
            let expected = Self.weaponNames[method] ?? "[unknown weapon]"
            #expect(NativeGame.chatWeaponName(forMeansOfDeath: method.rawValue) == expected, "\(method)")
        }
        #expect(NativeGame.chatWeaponName(forMeansOfDeath: -1) == "[unknown weapon]")
        #expect(NativeGame.chatWeaponName(forMeansOfDeath: 64) == "[unknown weapon]")
    }

    @Test("A random weapon takes one draw and scales it by 8.9")
    func randomWeaponTakesOneDraw() {
        let names = [
            "Gauntlet", "Shotgun", "Machinegun", "Grenade Launcher", "Rocket Launcher", "Plasmagun", "Railgun",
            "Lightning Gun", "BFG10K",
        ]
        var random = GameRandom(seed: 1234)
        var check = random
        var seen = Set<String>()
        for _ in 0..<2000 {
            let name = NativeGame.randomChatWeaponName(using: &random)
            let index = Int(Float(check.next() & 0x7fff) / 32767 * Float(8.9))
            #expect(name == names[min(index, 8)])
            #expect(random == check)
            seen.insert(name)
        }
        #expect(seen.count == names.count)
    }

    @Test("Rankings count ties as both first and last")
    func rankingsCountTies() {
        #expect(NativeGame.isFirst(score: 5, among: [5, 3, 5]))
        #expect(!NativeGame.isFirst(score: 4, among: [5, 4]))
        #expect(NativeGame.isLast(score: 3, among: [5, 3, 3]))
        #expect(!NativeGame.isLast(score: 4, among: [3, 4]))
        #expect(NativeGame.isFirst(score: 0, among: []) && NativeGame.isLast(score: 0, among: []))
    }

    @Test("The leader and the last are the first of their score, else client 0")
    func leaderAndLastAreFirstOfTheirScore() {
        let scores: [(client: Int, score: Int32)] = [(2, 4), (5, 9), (7, 9), (9, -2), (11, -2)]
        #expect(NativeGame.firstRanked(scores) == 5)
        #expect(NativeGame.lastRanked(scores) == 9)
        #expect(NativeGame.firstRanked([]) == 0)
        #expect(NativeGame.lastRanked([]) == 0)
        #expect(NativeGame.firstRanked([(3, -999_999)]) == 0)
        #expect(NativeGame.lastRanked([(3, 999_999)]) == 0)
    }
}
