// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The team menu's choices, as their `id`s in `ui_team.c`.
///
/// Each choice sends the server a `team` command and closes every menu.
///
/// ```swift
/// let choice = TeamMenuItem(rawValue: 101)  // .blue
/// ```
enum TeamMenuItem: Int32, CaseIterable {
    /// Joining the red team (`ID_JOINRED`).
    case red = 100

    /// Joining the blue team (`ID_JOINBLUE`).
    case blue = 101

    /// Joining a game without teams (`ID_JOINGAME`).
    case free = 102

    /// Watching (`ID_SPECTATE`).
    case spectator = 103

    /// The choice's text.
    var title: String {
        switch self {
        case .red: "JOIN RED"
        case .blue: "JOIN BLUE"
        case .free: "JOIN GAME"
        case .spectator: "SPECTATE"
        }
    }

    /// The command the choice queues.
    var command: String {
        switch self {
        case .red: "cmd team red\n"
        case .blue: "cmd team blue\n"
        case .free: "cmd team free\n"
        case .spectator: "cmd team spectator\n"
        }
    }
}

extension NativeUserInterface {
    /// Opens the team choice over the game (`UI_TeamMainMenu` and `TeamMain_MenuInit`, `ui_team.c`).
    ///
    /// The server's game type grays the teams in a game without them, and JOIN GAME in any other.
    ///
    /// ```swift
    /// try teamMenu()
    /// ```
    ///
    /// - Throws: `EngineError` when the menu can't be opened.
    mutating func teamMenu() throws(EngineError) {
        registerPictures([MenuArt.cutFrame])
        menus[.team] = MenuFramework(wrapsAround: true)
        var frame = MenuItem(type: .bitmap, name: MenuArt.cutFrame, x: 142, y: 118)
        frame.flags = .inactive
        frame.bitmap.width = 359
        frame.bitmap.height = 256
        try addItem(frame, to: .team)
        let gameType = NativeGame.value(of: "g_gametype", in: information(Self.serverInformationString))
            .bytecodeInteger
        let hasTeams = gameType > GameType.singlePlayer.rawValue || gameType < GameType.freeForAll.rawValue
        for (index, choice) in TeamMenuItem.allCases.enumerated() {
            var item = MenuItem(type: .proportionalText, x: 320, y: 194 + Int32(index) * 20)
            item.flags = [.centreJustify, .pulseIfFocus]
            item.identifier = choice.rawValue
            item.callback = .team
            item.text = MenuText(string: choice.title, style: [.centre, .smallFont], colour: Self.colourRed)
            switch choice {
            case .red where !hasTeams, .blue where !hasTeams, .free where hasTeams: item.flags.insert(.grayed)
            default: break
            }
            try addItem(item, to: .team)
        }
        try pushMenu(.team)
    }

    /// Asks the server for a team and closes every menu (`TeamMain_MenuEvent`, `ui_team.c`).
    ///
    /// - Parameters:
    ///   - identifier: The choice's `id`.
    ///   - event: What happened to it; only choosing it does anything.
    /// - Throws: `EngineError` when queuing the command or closing the menus fails.
    mutating func teamMenuEvent(_ identifier: Int32, event: MenuEvent) throws(EngineError) {
        guard event == .activated, let choice = TeamMenuItem(rawValue: identifier) else { return }
        try services.executeText(choice.command, timing: .append)
        try forceMenuOff()
    }
}
