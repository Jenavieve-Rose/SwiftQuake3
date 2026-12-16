// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands

@testable import Quake3Client

/// The scripted sessions T13.8 plays through both user interfaces, grouped by the chunk of 13.7 that ports them.
///
/// A chunk that ports menus adds its sessions to its group here, and enables its test in ``MenuSessionTests``.
extension MenuSession {
    /// The sessions the framework alone answers (13.7a).
    ///
    /// No menu is open, so they reach `UI_Init`, the cursor that `UI_Refresh` draws, the mouse and keys with no
    /// menu, the console commands that open none, and the exports of `vmMain`. The client plays them in the
    /// cinematic state, because a disconnected client asks for the main menu at every frame.
    static let framework: [MenuSession] = [
        MenuSession(
            "starts and draws the cursor, which the mouse moves only in a menu", chunk: "13.7a",
            steps: [
                .catchers(2), .connection(.cinematic), .frame(16), .mouse(x: 40, y: 25), .frame(16),
                .mouse(x: -1000, y: -1000), .frame(16),
                .mouse(x: 5000, y: 5000), .frame(16, count: 3), .mouse(x: -300, y: -200), .frame(50),
            ]),
        MenuSession(
            "keys and characters with no menu open change nothing", chunk: "13.7a",
            steps: [.catchers(2), .connection(.cinematic), .frame(16)] + MenuSessionStep.press(.function(11) ?? .escape)
                + MenuSessionStep.press(.function(12) ?? .escape) + MenuSessionStep.press(.escape)
                + MenuSessionStep.press(.mouse1) + MenuSessionStep.type("q3") + [.frame(16)]),
        MenuSession(
            "console commands that open no menu", chunk: "13.7a",
            steps: [
                .catchers(2), .connection(.cinematic), .frame(16), .console("iamacheater"), .console("iamamonkey"),
                .console("ui_sp_unlock_nonsense"), .console("set g_spScores1 \\l1\\1"), .frame(16),
            ]),
        MenuSession(
            "exports and menus the framework answers", chunk: "13.7a",
            steps: [
                .call(.getVersion), .call(.hasUniqueCDKey), .call(.isFullscreen), .export(99, []), .export(-1, []),
                .catchers(2), .call(.isFullscreen), .menu(5), .menu(6), .menu(42), .menu(0), .call(.isFullscreen),
                .catchers(2), .connection(.cinematic), .frame(16), .call(.shutdown), .call(.initialise, 0),
                .catchers(2), .connection(.cinematic), .frame(16),
            ]),
    ]

    /// The steps that reach the main menu: a disconnected client asks for it at a frame with no menu open, the
    /// CD-key menu comes first and sets `ui_cdkeychecked`, which the console can't, and Escape leaves it.
    static let openMain: [MenuSessionStep] = [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)]

    /// Steps that open the main menu, then the setup menu, then the system setup on its graphics page.
    static let openSystem: [MenuSessionStep] =
        openMain + MenuSessionStep.click(320, 214) + [.frame(16)] + MenuSessionStep.click(320, 214) + [.frame(16)]

    /// The sessions that need the main menu, the setup menus and the options (13.7b).
    ///
    /// The client stays disconnected, so a frame with no menu open asks for the main menu, which shows the CD key
    /// first until `ui_cdkeychecked` is set. The compared clients have Team Arena and twenty more mods, so the main
    /// menu has eight items, 34 apart from 146 down; setup's six start at 146 too.
    static let mainAndSetup: [MenuSession] = [
        MenuSession(
            "the CD key menu edits and accepts a key, then the main menu opens", chunk: "13.7b",
            steps: [.frame(16)] + MenuSessionStep.type("2A3b") + MenuSessionStep.press(.leftArrow)
                + MenuSessionStep.press(.leftArrow) + MenuSessionStep.type("7") + MenuSessionStep.press(.delete)
                + MenuSessionStep.type("\u{8}") + [.frame(16)] + MenuSessionStep.press(.insert)
                + MenuSessionStep.type("cd") + MenuSessionStep.press(.end) + MenuSessionStep.press(.home)
                + [.frame(16)] + MenuSessionStep.press(.insert) + MenuSessionStep.type("ghjlprstwxyz!")
                + [.frame(16, count: 3)] + MenuSessionStep.press(.tab) + [.frame(16)]
                + MenuSessionStep.click(580, 448) + [.frame(16), .frame(16)]),
        MenuSession(
            "the mouse and keys over the main menu, its mods and its exit", chunk: "13.7b",
            steps: openMain
                + (0..<8).flatMap { MenuSessionStep.point(320, 146 + 34 * $0) + [.frame(16)] }
                + MenuSessionStep.press(.upArrow) + MenuSessionStep.press(.upArrow)
                + MenuSessionStep.press(.downArrow) + [.frame(16)] + MenuSessionStep.press(.function(11) ?? .escape)
                + [.frame(16)] + MenuSessionStep.press(.function(11) ?? .escape) + MenuSessionStep.click(320, 350)
                + [.frame(16)] + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.downArrow)
                + MenuSessionStep.press(.pageDown) + [.frame(16)] + MenuSessionStep.press(.end)
                + MenuSessionStep.press(.upArrow) + [.frame(16)] + MenuSessionStep.press(.pageUp)
                + MenuSessionStep.press(.home) + MenuSessionStep.type("m") + [.frame(16)]
                + MenuSessionStep.click(320, 218) + [.frame(16)] + MenuSessionStep.press(.mouseWheelDown)
                + MenuSessionStep.press(.tab) + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)]
                + MenuSessionStep.click(320, 384) + [.frame(16)] + MenuSessionStep.press(.rightArrow)
                + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.click(320, 384)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("y")) + [.frame(16)] + MenuSessionStep.type("x")
                + MenuSessionStep.press(.space)),
        MenuSession(
            "a mod chosen from the list is loaded", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 350) + [.frame(16)] + MenuSessionStep.click(320, 300)
                + [.frame(16)] + MenuSessionStep.click(580, 448)),
        MenuSession(
            "TEAM ARENA restarts the game in its folder", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 316)),
        MenuSession(
            "the setup menu, the CD key over it and the defaults question", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 214)
                + [.frame(16)] + (0..<6).flatMap { MenuSessionStep.point(320, 146 + 34 * $0) + [.frame(16)] }
                + MenuSessionStep.point(60, 448) + [.frame(16)] + MenuSessionStep.click(320, 282) + [.frame(16)]
                + MenuSessionStep.point(60, 448) + [.frame(16)] + MenuSessionStep.press(.mouse1) + [.frame(16)]
                + MenuSessionStep.click(320, 316) + [.frame(16)] + MenuSessionStep.press(.leftArrow)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("n")) + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.click(320, 214) + [.frame(16)]
                + MenuSessionStep.click(320, 316) + [.frame(16)] + MenuSessionStep.press(KeyCode("y"))),
        MenuSession(
            "the player settings: name, handicap, effects and model", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 214)
                + [.frame(16)] + MenuSessionStep.click(320, 146) + [.frame(16, count: 3)]
                + MenuSessionStep.type("^1Red^7Guy\u{8}") + MenuSessionStep.press(.home) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.leftArrow) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.mouse1) + [.frame(16)] + MenuSessionStep.point(250, 330)
                + MenuSessionStep.press(.leftArrow) + [.frame(16)] + MenuSessionStep.point(560, 448)
                + [.frame(16)] + MenuSessionStep.point(300, 20) + [.frame(100, count: 5)]
                + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.click(320, 146)
                + [.frame(16, count: 2)] + MenuSessionStep.click(60, 448) + [.frame(16)]),
        MenuSession(
            "the game options: the crosshair, every switch and the team overlay", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 214) + [.frame(16)] + MenuSessionStep.click(320, 248)
                + [.frame(16)] + MenuSessionStep.press(.enter) + MenuSessionStep.press(.enter) + [.frame(16)]
                + MenuSessionStep.press(.downArrow) + MenuSessionStep.press(.enter) + [.frame(16)]
                + [170, 186, 204, 222, 240, 258, 276, 294, 330].flatMap {
                    MenuSessionStep.click(380, $0) + [.frame(16)]
                }
                + MenuSessionStep.point(380, 312) + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.leftArrow) + [.frame(16)]
                + MenuSessionStep.press(.mouse1) + MenuSessionStep.press(.mouse1) + [.frame(16)]
                + MenuSessionStep.press(.function(11) ?? .escape) + MenuSessionStep.click(360, 150) + [.frame(16)]
                + MenuSessionStep.press(.function(11) ?? .escape) + MenuSessionStep.press(.escape) + [.frame(16)]
                + MenuSessionStep.click(320, 248) + [.frame(16)] + MenuSessionStep.click(60, 448) + [.frame(16)]),
        MenuSession(
            "the system pages: graphics, driver information, display, sound and network", chunk: "13.7b",
            steps: openSystem
                + [136, 172, 172, 190, 208, 226, 244, 262, 280, 316, 334].flatMap {
                    MenuSessionStep.click(420, $0) + [.frame(16)]
                }
                + MenuSessionStep.point(420, 136) + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.leftArrow) + [.frame(16)] + MenuSessionStep.point(440, 298)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.mouse1) + [.frame(16)]
                + MenuSessionStep.click(320, 366) + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)]
                + MenuSessionStep.click(180, 220) + [.frame(16)] + MenuSessionStep.point(440, 226)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.leftArrow)
                + MenuSessionStep.press(.leftArrow) + MenuSessionStep.point(440, 244)
                + MenuSessionStep.press(.rightArrow) + [.frame(16)] + MenuSessionStep.click(180, 247) + [.frame(16)]
                + MenuSessionStep.point(440, 217) + MenuSessionStep.press(.leftArrow)
                + MenuSessionStep.point(440, 235) + MenuSessionStep.press(.rightArrow) + [.frame(16)]
                + MenuSessionStep.click(180, 274) + [.frame(16)] + MenuSessionStep.click(420, 226)
                + MenuSessionStep.press(.rightArrow) + MenuSessionStep.press(.rightArrow) + [.frame(16)]
                + MenuSessionStep.press(.upArrow) + MenuSessionStep.press(.enter) + [.frame(16)]
                + MenuSessionStep.click(180, 193) + [.frame(16)] + MenuSessionStep.click(420, 136) + [.frame(16)]
                + MenuSessionStep.click(580, 448)),
        MenuSession(
            "a new sound quality closes the menus and restarts the sound", chunk: "13.7b",
            steps: openSystem + MenuSessionStep.click(180, 247) + [.frame(16)] + MenuSessionStep.click(420, 253)),
        MenuSession(
            "the player model: icons, pages, arrows and the choice kept", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 214) + [.frame(16)] + MenuSessionStep.click(320, 146)
                + [.frame(16)] + MenuSessionStep.click(580, 448) + [.frame(16)] + MenuSessionStep.point(82, 91)
                + [.frame(16)] + MenuSessionStep.click(152, 91) + [.frame(16)] + MenuSessionStep.press(.rightArrow)
                + MenuSessionStep.press(.leftArrow) + [.frame(16)] + MenuSessionStep.click(218, 356) + [.frame(16)]
                + MenuSessionStep.click(82, 91) + [.frame(16)] + MenuSessionStep.press(.leftArrow) + [.frame(16)]
                + MenuSessionStep.point(292, 301) + MenuSessionStep.press(.rightArrow) + [.frame(16)]
                + MenuSessionStep.click(218, 356) + MenuSessionStep.click(218, 356) + [.frame(16)]
                + MenuSessionStep.click(222, 231) + [.frame(16)] + MenuSessionStep.click(157, 356) + [.frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16, count: 2)] + MenuSessionStep.click(580, 448)
                + [.frame(16)] + MenuSessionStep.click(60, 448) + [.frame(16)]),
        MenuSession(
            "the controls: every group, a key bound, a binding cleared and the changes kept", chunk: "13.7b",
            steps: openMain + MenuSessionStep.click(320, 214) + [.frame(16)] + MenuSessionStep.click(320, 180)
                + [.frame(16)] + MenuSessionStep.point(330, 204) + [.frame(16)] + MenuSessionStep.press(.mouse1)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("k")) + [.frame(16)] + MenuSessionStep.press(.enter)
                + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)] + MenuSessionStep.press(.backspace)
                + [.frame(16)] + MenuSessionStep.point(330, 236) + [.frame(16)] + MenuSessionStep.click(330, 172)
                + [.frame(16)] + MenuSessionStep.point(360, 156) + MenuSessionStep.press(.rightArrow) + [.frame(16)]
                + MenuSessionStep.click(120, 221) + [.frame(16)] + MenuSessionStep.click(330, 188) + [.frame(16)]
                + MenuSessionStep.press(.upArrow) + [.frame(16)] + MenuSessionStep.click(120, 248) + [.frame(16)]
                + MenuSessionStep.point(330, 268) + [.frame(16)] + MenuSessionStep.click(120, 275) + [.frame(16)]
                + MenuSessionStep.click(330, 236) + MenuSessionStep.press(KeyCode("x")) + [.frame(16)]
                + MenuSessionStep.click(120, 194) + [.frame(16)] + MenuSessionStep.press(.escape) + [.frame(16)]),
        MenuSession(
            "the last error shows in place of the main menu until a key", chunk: "13.7b",
            steps: [
                .frame(16),
                .console(
                    "set com_errorMessage \"Couldn't load an important file that the level needs, so the game "
                        + "went back to the menu\""),
            ] + MenuSessionStep.press(.escape) + [.frame(16), .frame(16)] + MenuSessionStep.press(.enter)
                + [.frame(16)]),
        MenuSession(
            "the CD questions: yes, escape and no", chunk: "13.7b",
            steps: [.menu(3), .frame(16)] + MenuSessionStep.press(KeyCode("y")) + [.menu(4), .frame(16)]
                + MenuSessionStep.press(.escape) + [.menu(3), .frame(16)] + MenuSessionStep.press(.rightArrow)
                + [.frame(16)] + MenuSessionStep.press(KeyCode("n"))),
        MenuSession(
            "ui_cdkey opens the key over the main menu", chunk: "13.7b",
            steps: openMain + [.console("ui_cdkey"), .frame(16)]
                + MenuSessionStep.press(.escape) + [.frame(16)]),
        MenuSession("ui_cache loads every menu's media", chunk: "13.7b", steps: [.console("ui_cache")]),
        MenuSession(
            "ui_cache for the build scripts also loads sounds and level shots", chunk: "13.7b",
            steps: [.console("set com_buildscript 1"), .console("ui_cache")]),
    ]
}
