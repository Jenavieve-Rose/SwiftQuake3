// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// A console command the native `cgame` module runs itself (`commands`, `cg_consolecmds.c`).
///
/// The raw value is the command's name; the cases are in id's order, which is the order they are added.
///
/// ```swift
/// if let command = ClientGameCommand(named: services.argument(0)) { try run(command) }
/// ```
enum ClientGameCommand: String, CaseIterable, Sendable {
    /// Shows a model as the view's gun (`testgun`).
    case testGun = "testgun"

    /// Shows a model in front of the view (`testmodel`).
    case testModel = "testmodel"

    /// Moves the test model to its next frame (`nextframe`).
    case nextFrame = "nextframe"

    /// Moves the test model to its previous frame (`prevframe`).
    case previousFrame = "prevframe"

    /// Shows the test model's next skin (`nextskin`).
    case nextSkin = "nextskin"

    /// Shows the test model's previous skin (`prevskin`).
    case previousSkin = "prevskin"

    /// Prints the view's place and yaw (`viewpos`).
    case viewPosition = "viewpos"

    /// Shows the scores while the button is held (`+scores`).
    case scoresDown = "+scores"

    /// Hides the scores (`-scores`).
    case scoresUp = "-scores"

    /// Zooms while the button is held (`+zoom`).
    case zoomDown = "+zoom"

    /// Stops zooming (`-zoom`).
    case zoomUp = "-zoom"

    /// Makes the view 10% bigger (`sizeup`).
    case sizeUp = "sizeup"

    /// Makes the view 10% smaller (`sizedown`).
    case sizeDown = "sizedown"

    /// Selects the next weapon (`weapnext`).
    case nextWeapon = "weapnext"

    /// Selects the previous weapon (`weapprev`).
    case previousWeapon = "weapprev"

    /// Selects a weapon by number (`weapon`).
    case weapon = "weapon"

    /// Says something to the player under the crosshair (`tell_target`).
    case tellTarget = "tell_target"

    /// Says something to the last attacker (`tell_attacker`).
    case tellAttacker = "tell_attacker"

    /// Sends a voice chat to the player under the crosshair (`vtell_target`).
    case voiceTellTarget = "vtell_target"

    /// Sends a voice chat to the last attacker (`vtell_attacker`).
    case voiceTellAttacker = "vtell_attacker"

    /// Sends a game command about the player under the crosshair (`tcmd`).
    case targetCommand = "tcmd"

    /// Turns the orbiting camera on or off, in developer mode (`startOrbit`).
    case startOrbit = "startOrbit"

    /// Loads the players whose models were deferred (`loaddeferred`).
    case loadDeferred = "loaddeferred"

    /// Returns the command with a name, matched without regard to case as `Q_stricmp` matches.
    ///
    /// - Parameter name: The name typed.
    init?(named name: String) {
        guard let command = Self.allCases.first(where: { $0.rawValue.matchesIgnoringCase(name) }) else {
            return nil
        }
        self = command
    }

    /// The server's commands the module adds so that the console completes them (`CG_InitConsoleCommands`).
    static let serverCommands = [
        "kill", "say", "say_team", "tell", "vsay", "vsay_team", "vtell", "vtaunt", "vosay", "vosay_team", "votell",
        "give", "god", "notarget", "noclip", "team", "follow", "levelshot", "addbot", "setviewpos", "callvote", "vote",
        "callteamvote", "teamvote", "stats", "teamtask", "loaddefered",
    ]
}

extension NativeClientGame {
    /// Adds the module's commands and the server's to the console (`CG_InitConsoleCommands`).
    func registerConsoleCommands() {
        for command in ClientGameCommand.allCases {
            services.addCommand(command.rawValue)
        }
        for name in ClientGameCommand.serverCommands {
            services.addCommand(name)
        }
    }

    /// Runs the console command being run if it is the module's (`CG_ConsoleCommand`, `cg_consolecmds.c`).
    ///
    /// - Returns: `true` if the module ran the command; `false` when the client should send it to the server.
    /// - Throws: `EngineError` when the client refuses a call, or a model's files are malformed.
    mutating func runConsoleCommand() throws(EngineError) -> Bool {
        guard let command = ClientGameCommand(named: argument(0)) else { return false }
        switch command {
        case .testGun: testGun()
        case .testModel: testModel()
        case .nextFrame: nextTestModelFrame()
        case .previousFrame: previousTestModelFrame()
        case .nextSkin: nextTestModelSkin()
        case .previousSkin: previousTestModelSkin()
        case .viewPosition:
            let origin = view.renderView.origin
            print(
                "(%i %i %i) : %i\n", .integer(Int32(truncating: origin.x)), .integer(Int32(truncating: origin.y)),
                .integer(Int32(truncating: origin.z)), .integer(Int32(truncating: view.renderViewAngles.y)))
        case .scoresDown: try scoresDown()
        case .scoresUp:
            if screen.isShowingScores {
                screen.isShowingScores = false
                screen.scoreFadeTime = view.time
            }
        case .zoomDown: zoomDown()
        case .zoomUp: zoomUp()
        case .sizeUp: try services.setVariable("cg_viewsize", to: "\(variable(.viewSize).integer + 10)")
        case .sizeDown: try services.setVariable("cg_viewsize", to: "\(variable(.viewSize).integer - 10)")
        case .nextWeapon: nextWeapon()
        case .previousWeapon: previousWeapon()
        case .weapon: selectWeapon()
        case .tellTarget: try tell("tell", client: crosshairPlayer())
        case .tellAttacker: try tell("tell", client: lastAttacker())
        case .voiceTellTarget: try tell("vtell", client: crosshairPlayer())
        case .voiceTellAttacker: try tell("vtell", client: lastAttacker())
        case .targetCommand:
            let target = crosshairPlayer()
            if target == 0 { break }
            let value = Self.limited(argument(1), to: 4).bytecodeInteger
            services.addConsoleText("gc \(target) \(value)")
        case .startOrbit: try startOrbit()
        case .loadDeferred: try loadDeferredPlayers()
        }
        return true
    }

    /// Returns the client under the crosshair in the last second, or -1 (`CG_CrosshairPlayer`, `cg_main.c`).
    ///
    /// - Returns: The client number, or -1.
    public func crosshairPlayer() -> Int32 {
        view.time > screen.crosshairClientTime + 1000 ? -1 : screen.crosshairClientNumber
    }

    /// Returns the client who last hurt the player, or -1 (`CG_LastAttacker`, `cg_main.c`).
    ///
    /// - Returns: The client number, or -1.
    public func lastAttacker() -> Int32 {
        guard screen.attackerTime != 0, let snapshot = view.snapshot else { return -1 }
        return snapshot.player.persistent[PersistentStatistic.attacker.rawValue]
    }

    /// Asks the server for the scores at most every two seconds and shows them (`CG_ScoresDown_f`).
    ///
    /// - Throws: `EngineError` when the command can't be sent.
    private mutating func scoresDown() throws(EngineError) {
        if screen.scoresRequestTime + 2000 < view.time {
            screen.scoresRequestTime = view.time
            try services.sendClientCommand("score")
            if !screen.isShowingScores {
                screen.isShowingScores = true
                screen.scoreCount = 0
            }
        } else {
            screen.isShowingScores = true
        }
    }

    /// Sends a message to a client, unless there is none (`CG_TellTarget_f` and its kin).
    ///
    /// - Parameters:
    ///   - command: `tell` or `vtell`.
    ///   - client: The client, or -1 for none.
    /// - Throws: `EngineError` when the command can't be sent.
    private func tell(_ command: String, client: Int32) throws(EngineError) {
        if client == -1 { return }
        let message = Self.limited(services.argumentsText(), to: 128)
        try services.sendClientCommand(
            formatted(
                capacity: 128, "%s %i %s", .string(command), .integer(client),
                .string(message)))
    }

    /// Turns the orbiting camera on or off, in developer mode only (`CG_StartOrbit_f`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    private func startOrbit() throws(EngineError) {
        if services.variableText("developer").bytecodeInteger == 0 { return }
        if variable(.cameraOrbit).value != 0 {
            try services.setVariable("cg_cameraOrbit", to: "0")
            try services.setVariable("cg_thirdPerson", to: "0")
        } else {
            try services.setVariable("cg_cameraOrbit", to: "5")
            try services.setVariable("cg_thirdPerson", to: "1")
            try services.setVariable("cg_thirdPersonAngle", to: "0")
            try services.setVariable("cg_thirdPersonRange", to: "100")
        }
    }

    /// Returns text formatted as `Com_sprintf` formats it into a buffer of `capacity` bytes, printing a warning
    /// when it doesn't fit (`Com_sprintf`, `q_shared.c`).
    ///
    /// - Parameters:
    ///   - capacity: The buffer's size, its terminating zero included.
    ///   - format: The format, as the bytecode's `vsprintf` reads it.
    ///   - arguments: The values the format reads.
    /// - Returns: The text, cut to `capacity - 1` bytes.
    func formatted(capacity: Int, _ format: String, _ arguments: QVMArgument...) -> String {
        let text = QVMFormat.format(format, arguments: arguments)
        let length = text.gameBytes.count
        if length >= capacity {
            print("Com_sprintf: overflow of %i in %i\n", .integer(Int32(length)), .integer(Int32(capacity)))
        }
        return String(gameBytes: text.gameBytes.prefix(capacity - 1))
    }
}
