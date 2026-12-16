// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands

@testable import Quake3Client

/// The sessions of the single-player menus (13.7e): the level menu, the difficulty, the results, and the
/// start-server menu opened from single player.
///
/// The player's progress lives in variables, which the sessions set as a saved game would hold them; the
/// results come from the `postgame` command a level's end sends, with the configuration strings of the level
/// that ended.
extension MenuSession {
    /// Steps that open the main menu, then the level menu.
    static let openLevels: [MenuSessionStep] = openMain + MenuSessionStep.click(320, 146) + [.frame(16)]

    /// Progress partway through: tier 1 won at several skills, one level of tier 2 lost, and some medals.
    static let progress: [MenuSessionStep] = [
        .console("iamacheater"), .variable("g_spScores1", "\\l4\\1\\l5\\3"),
        .variable("g_spScores3", "\\l0\\1\\l1\\1\\l2\\2"), .variable("g_spScores4", "\\l3\\1"),
        .variable("g_spAwards", "\\a0\\3\\a1\\12\\a2\\1500\\a3\\1\\a4\\250\\a5\\2000000"),
        .variable("name", "^1Ran^7ger"),
    ]

    /// The steps that make the player's client see the end of a level: the server's info and id, and the
    /// players' names.
    static let levelEnd: [MenuSessionStep] =
        [
            .connection(.cinematic), .configurationString(0, "\\mapname\\q3dm1\\g_gametype\\2"),
            .configurationString(1, "\\sv_serverid\\4321"),
        ]
        + [
            (0, "\\n\\^1Sarge"), (1, "\\n\\Ranger"), (2, "\\n\\Visor"), (3, "\\n\\Doom"),
            (4, "\\n\\AVeryLongNameThatTheProportionalFontCannotFitOnThePodium"),
        ].map { .configurationString(playersString + $0.0, $0.1) }

    /// The sessions that need the single-player menus (13.7e).
    static let singlePlayer: [MenuSession] = levels + postgames

    /// The level menu, the difficulty and the start-server menu it opens.
    static let levels: [MenuSession] = [
        MenuSession(
            "the level menu from the console", chunk: "13.7e",
            steps: [.catchers(2), .console("levelselect"), .frame(16)] + MenuSessionStep.click(614, 120)
                + [.frame(16)] + MenuSessionStep.click(26, 120) + [.frame(16)]),
        MenuSession(
            "a new game: training, a locked tier, the difficulty and FIGHT", chunk: "13.7e",
            steps: [.variable("g_spSkill", "9")] + openLevels + MenuSessionStep.click(614, 120) + [.frame(16)]
                + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(26, 120) + [.frame(16)]
                + MenuSessionStep.click(320, 112) + MenuSessionStep.click(576, 448) + [.frame(16)]
                + MenuSessionStep.click(320, 208) + [.frame(16)] + MenuSessionStep.click(320, 293) + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.click(576, 448) + [.frame(16)]
                + MenuSessionStep.click(576, 448)),
        MenuSession(
            "the level menu after some wins: tiers, levels, medals and the player", chunk: "13.7e",
            steps: progress + [.variable("ui_spSelection", "4")] + openLevels
                + [110, 250, 390, 530].flatMap { MenuSessionStep.point($0, 112) + [.frame(16)] }
                + MenuSessionStep.click(250, 112) + [.frame(16)] + MenuSessionStep.click(392, 364)
                + MenuSessionStep.click(200, 364) + [.frame(16)] + MenuSessionStep.click(26, 120) + [.frame(16)]
                + MenuSessionStep.click(26, 120) + [.frame(16)]
                + (0..<9).flatMap { _ in MenuSessionStep.click(614, 120) + [.frame(16)] }
                + [.variable("model", "sarge/blue"), .frame(16)] + MenuSessionStep.click(320, 372) + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.click(64, 448) + [.frame(16)]),
        MenuSession(
            "RESET asks, then clears the progress", chunk: "13.7e",
            steps: progress + openLevels + MenuSessionStep.click(234, 448) + [.frame(16)]
                + MenuSessionStep.press(KeyCode("n")) + [.frame(16)] + MenuSessionStep.click(234, 448)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("y")) + [.frame(16)]),
        MenuSession(
            "iamacheater rebuilds the open level menu", chunk: "13.7e",
            steps: openLevels + [.console("iamacheater"), .frame(16), .console("iamamonkey"), .frame(16)]),
        MenuSession(
            "SKIRMISH starts a server with the map's bots", chunk: "13.7e",
            steps: openLevels + MenuSessionStep.click(406, 448) + [.frame(16)] + MenuSessionStep.click(380, 150)
                + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(170, 84)
                + MenuSessionStep.click(60, 196) + [.frame(16)] + MenuSessionStep.click(140, 138) + [.frame(16)]
                + MenuSessionStep.click(282, 198) + MenuSessionStep.click(576, 448) + [.frame(16, count: 2)]
                + MenuSessionStep.click(576, 448)),
        MenuSession(
            "SKIRMISH as a team game, then back", chunk: "13.7e",
            steps: openLevels + MenuSessionStep.click(406, 448) + [.frame(16)] + MenuSessionStep.click(320, 372)
                + MenuSessionStep.click(320, 372) + MenuSessionStep.click(320, 372) + [.frame(16)]
                + MenuSessionStep.click(576, 448) + [.frame(16)] + MenuSessionStep.click(64, 448) + [.frame(16)]
                + MenuSessionStep.click(64, 448) + [.frame(16)]),
    ]

    /// The results of a level: won, lost, completing a tier, and closed by a new level.
    static let postgames: [MenuSession] = [
        MenuSession(
            "the results of a win: podium, medals, scoreboard and NEXT", chunk: "13.7e",
            steps: levelEnd + [.variable("ui_spScoreboard", "1"), .variable("g_spSkill", "3")]
                + [.console("postgame 5 1 62 3 2 1 150 1  1 0 20  0 1 15  2 16385 8  3 16385 8  4 4 2")]
                + MenuSessionStep.press(.space) + [.frame(500, count: 40)] + MenuSessionStep.point(320, 448)
                + [.frame(16)] + MenuSessionStep.click(576, 448)),
        MenuSession(
            "the results of a loss, skipped with keys, then REPLAY", chunk: "13.7e",
            steps: levelEnd + [.console("postgame 3 1 20 0 0 0 7 0  0 0 15  1 1 9  2 2 3"), .frame(16)]
                + [.frame(400, count: 4)] + MenuSessionStep.press(.space) + [.frame(100)]
                + MenuSessionStep.press(.space) + [.frame(300)] + MenuSessionStep.press(.space) + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(300)] + MenuSessionStep.click(320, 448)),
        MenuSession(
            "a win that completes a tier queues its film", chunk: "13.7e",
            steps: levelEnd + [.variable("g_spScores2", "\\l0\\1\\l1\\1\\l2\\1\\l3\\1\\l4\\1\\l5\\1\\l6\\1\\l7\\1")]
                + [.console("postgame 2 1 0 0 0 0 0 0  1 0 20  0 1 15"), .frame(2000)]
                + MenuSessionStep.press(.space) + [.frame(300)] + MenuSessionStep.press(.space) + [.frame(300)]),
        MenuSession(
            "the results, then MENU", chunk: "13.7e",
            steps: levelEnd + [.variable("g_spVideos", "\\tier1\\1\\tier2\\1\\tier3\\1")]
                + [.console("postgame 2 1 0 0 0 0 0 0  1 0 20  0 1 15"), .frame(2000)]
                + MenuSessionStep.press(.space) + [.frame(300)] + MenuSessionStep.press(.space) + [.frame(300)]
                + MenuSessionStep.click(64, 448)),
        MenuSession(
            "the results close when a new level starts, and a map that is no arena opens none", chunk: "13.7e",
            steps: levelEnd + [.console("postgame 2 0 0 0 0 0 0 0  0 0 20  1 1 15"), .frame(16)]
                + [.configurationString(1, "\\sv_serverid\\4322"), .frame(16)]
                + [
                    .configurationString(0, "\\mapname\\nomap"), .console("postgame 2 0 0 0 0 0 0 0  0 0 20"),
                    .frame(16),
                ]),
    ]
}
