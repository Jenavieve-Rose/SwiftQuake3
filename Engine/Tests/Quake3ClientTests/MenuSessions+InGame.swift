// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands

@testable import Quake3Client

/// The sessions of the in-game, demo and film menus (13.7c), and the game state they play in.
///
/// No server runs in these sessions. Where a menu reads the server, ``localServer`` stands in for one: the
/// variables a local server sets and the configuration strings its game state would hold.
extension MenuSession {
    /// The first player's configuration string (`CS_PLAYERS`, `bg_public.h`).
    static let playersString = 544

    /// A team game's server information, as configuration string 0 holds it.
    static let teamServer =
        "\\sv_hostname\\Test Arena\\g_gametype\\3\\sv_maxclients\\12\\mapname\\q3dm17\\timelimit\\15"
        + "\\fraglimit\\20\\protocol\\68"

    /// The players' configuration strings of ``localServer``: the player on the red team, then bots and a person
    /// on both teams, one bot with colours in a name longer than the menus keep.
    static let players: [(Int, String)] = [
        (0, "\\n\\Player\\t\\1"), (1, "\\n\\^1Sarge\\t\\1\\skill\\3"), (2, "\\n\\Doom\\t\\2\\skill\\2"),
        (3, "\\n\\Human\\t\\2"), (4, "\\n\\^3AVeryLongBotNameThatGoesOnAndOnForever\\t\\1\\skill\\5"),
        (5, "\\n\\Anarki\\t\\2\\skill\\1"), (6, "\\n\\Hunter\\t\\1\\skill\\4"), (7, "\\n\\Klesk\\t\\2\\skill\\3"),
        (8, "\\n\\Lucy\\t\\1\\skill\\2"), (9, "\\n\\Major\\t\\2\\skill\\1"), (10, "\\n\\Orbb\\t\\1\\skill\\3"),
    ]

    /// The steps that make this machine look like it runs a team game with bots.
    static let localServer: [MenuSessionStep] =
        [
            .variable("sv_running", "1"), .variable("bot_enable", "1"), .variable("g_gametype", "3"),
            .configurationString(0, teamServer),
        ] + players.map { .configurationString(playersString + $0.0, $0.1) }

    /// The steps that open the in-game menu over a game, as escape does.
    static let openInGame: [MenuSessionStep] = [.connection(.cinematic), .menu(2), .frame(16)]

    /// The sessions that need the demo, film and in-game menus (13.7c).
    static let inGame: [MenuSession] = inGameMenus + inGameChoices + demosAndFilms

    /// The in-game menu and the menus it opens.
    static let inGameMenus: [MenuSession] = [
        MenuSession(
            "the in-game menu", chunk: "13.7c",
            steps: [.menu(2), .frame(16)] + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.downArrow)
                + [.frame(16)] + MenuSessionStep.press(.upArrow) + [.frame(16)] + MenuSessionStep.press(.escape)
                + [.frame(16)]),
        MenuSession(
            "the in-game menu of a local team game", chunk: "13.7c",
            steps: localServer + openInGame
                + (0..<10).flatMap { _ in MenuSessionStep.press(.downArrow) + [.frame(16)] }
                + [98, 126, 154, 182, 210, 238, 266, 294, 322, 350].flatMap {
                    MenuSessionStep.point(320, $0) + [.frame(16)]
                } + MenuSessionStep.click(320, 294) + [.frame(16)]),
        MenuSession(
            "START joins a team", chunk: "13.7c",
            steps: localServer + openInGame + MenuSessionStep.click(320, 98) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + [.frame(16)] + MenuSessionStep.press(.upArrow)
                + MenuSessionStep.press(.enter) + [.frame(16)]),
        MenuSession(
            "START without teams grays them", chunk: "13.7c",
            steps: [.configurationString(0, "\\g_gametype\\0\\sv_maxclients\\8")] + openInGame
                + MenuSessionStep.click(320, 98) + [.frame(16)] + MenuSessionStep.point(320, 202) + [.frame(16)]
                + MenuSessionStep.click(320, 262)),
        MenuSession(
            "ADD BOTS: scrolling, a name, skill, team and two bots added", chunk: "13.7c",
            steps: localServer + [.variable("g_spSkill", "4")] + openInGame + MenuSessionStep.click(320, 126)
                + [.frame(16)] + MenuSessionStep.click(232, 224) + MenuSessionStep.click(232, 224)
                + MenuSessionStep.click(232, 224) + [.frame(16)] + MenuSessionStep.click(232, 160) + [.frame(16)]
                + MenuSessionStep.click(290, 170) + [.frame(16)] + MenuSessionStep.point(340, 280)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.point(340, 296)
                + MenuSessionStep.press(.rightArrow) + [.frame(16)] + MenuSessionStep.click(384, 352)
                + MenuSessionStep.click(384, 352) + MenuSessionStep.click(256, 352)),
        MenuSession(
            "ADD BOTS outside team games", chunk: "13.7c",
            steps: localServer + [.configurationString(0, "\\g_gametype\\1")] + openInGame
                + MenuSessionStep.click(320, 126) + [.frame(16)] + MenuSessionStep.point(340, 296)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.click(384, 352)),
        MenuSession(
            "REMOVE BOTS: scrolling, a name and a kick", chunk: "13.7c",
            steps: localServer + openInGame + MenuSessionStep.click(320, 154) + [.frame(16)]
                + MenuSessionStep.click(232, 224) + MenuSessionStep.click(232, 224) + [.frame(16)]
                + MenuSessionStep.click(232, 160) + [.frame(16)] + MenuSessionStep.click(290, 190) + [.frame(16)]
                + MenuSessionStep.click(384, 352)),
        MenuSession(
            "SERVER INFO of a local server", chunk: "13.7c",
            steps: localServer + openInGame + MenuSessionStep.click(320, 238) + [.frame(16)]
                + MenuSessionStep.click(320, 380) + [.frame(16)] + MenuSessionStep.click(60, 448) + [.frame(16)]),
        MenuSession(
            "SERVER INFO adds a favourite", chunk: "13.7c",
            steps: [
                .configurationString(
                    0, (1...20).map { "\\key\($0)\\value \($0)" }.joined() + "\\last"),
                .console("set cl_currentServerAddress 192.168.0.7:27960"), .console("set server1 10.0.0.1"),
                .console("set server3 q3.example.org"),
            ] + openInGame + MenuSessionStep.click(320, 238) + [.frame(16)] + MenuSessionStep.click(320, 380)
                + [.frame(16)] + MenuSessionStep.click(320, 238) + MenuSessionStep.click(320, 380) + [.frame(16)]),
    ]

    /// The in-game menu's questions, its other choices and the team orders.
    static let inGameChoices: [MenuSession] = [
        MenuSession(
            "RESTART ARENA asks first", chunk: "13.7c",
            steps: localServer + openInGame + MenuSessionStep.click(320, 266) + [.frame(16)]
                + MenuSessionStep.press(KeyCode("n")) + [.frame(16)] + MenuSessionStep.click(320, 266)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("y"))),
        MenuSession(
            "EXIT GAME shows the credits", chunk: "13.7c",
            steps: openInGame + MenuSessionStep.click(320, 350) + [.frame(16)] + MenuSessionStep.press(KeyCode("y"))
                + [.frame(16)]),
        MenuSession(
            "LEAVE ARENA and SETUP", chunk: "13.7c",
            steps: openInGame + MenuSessionStep.click(320, 210) + [.frame(16)] + MenuSessionStep.press(.escape)
                + [.frame(16)] + MenuSessionStep.click(320, 322)),
        MenuSession(
            "TEAM ORDERS: everyone, then an order", chunk: "13.7c",
            steps: localServer + openInGame + MenuSessionStep.click(320, 182) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.upArrow) + [.frame(16)]
                + MenuSessionStep.click(320, 130) + [.frame(16)] + MenuSessionStep.press(.downArrow)
                + MenuSessionStep.press(.downArrow) + [.frame(16)] + MenuSessionStep.click(320, 184)),
        MenuSession(
            "ui_teamOrders in capture the flag, but not for a spectator or without teams", chunk: "13.7c",
            steps: [
                .connection(.cinematic), .configurationString(0, "\\g_gametype\\0"), .console("ui_teamorders"),
                .frame(16), .configurationString(0, "\\g_gametype\\4\\sv_maxclients\\4"),
                .configurationString(playersString, "\\n\\Player\\t\\3"), .console("ui_teamOrders"), .frame(16),
                .configurationString(playersString, "\\n\\Player\\t\\2"), .console("ui_teamOrders"), .frame(16),
            ] + MenuSessionStep.press(.enter) + [.frame(16)] + MenuSessionStep.press(.upArrow) + [.frame(16)]
                + MenuSessionStep.press(.enter)),
    ]

    /// The demos and cinematics menus.
    static let demosAndFilms: [MenuSession] = [
        MenuSession(
            "the demos: columns, arrows, letters and play", chunk: "13.7c",
            steps: [.variable("protocol", "68")] + openMain + MenuSessionStep.click(320, 248) + [.frame(16)]
                + MenuSessionStep.point(200, 150) + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.leftArrow) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.end) + [.frame(16)]
                + MenuSessionStep.press(.home) + MenuSessionStep.press(.pageDown) + MenuSessionStep.press(KeyCode("f"))
                + [.frame(16)] + MenuSessionStep.click(352, 424) + MenuSessionStep.click(352, 424)
                + MenuSessionStep.click(288, 424) + [.frame(16)] + MenuSessionStep.click(150, 180) + [.frame(16)]
                + MenuSessionStep.click(580, 448)),
        MenuSession(
            "the demos menu with no demos", chunk: "13.7c",
            steps: openMain + MenuSessionStep.click(320, 248) + [.frame(16)] + MenuSessionStep.press(.enter)
                + MenuSessionStep.point(580, 448) + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)]),
        MenuSession(
            "the films menu", chunk: "13.7c", steps: [.catchers(2), .console("ui_cinematics"), .frame(16)]),
        MenuSession(
            "the cinematics: tiers seen, the cursor placed and a film chosen", chunk: "13.7c",
            steps: [.variable("g_spVideos", "\\tier1\\1\\tier3\\1\\tier8\\1")] + openMain
                + MenuSessionStep.click(320, 282) + [.frame(16)]
                + (0..<4).flatMap { _ in MenuSessionStep.press(.downArrow) } + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16)]
                + [
                    .console("ui_cinematics 3"), .frame(16), .console("ui_cinematics 4"), .frame(16),
                    .console("ui_cinematics 40"), .console("ui_cinematics -9"), .frame(16),
                ] + MenuSessionStep.click(320, 380)),
        MenuSession(
            "the cinematics: ID LOGO", chunk: "13.7c",
            steps: openMain + MenuSessionStep.click(320, 282) + [.frame(16)] + MenuSessionStep.click(320, 110)),
    ]
}
