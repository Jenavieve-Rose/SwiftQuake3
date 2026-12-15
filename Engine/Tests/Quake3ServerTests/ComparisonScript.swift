// SPDX-License-Identifier: GPL-2.0-or-later

/// A script being written for a comparison of the native game module with the bytecode: players, Alice first,
/// who each send three random moves in each server frame of 50 milliseconds.
///
/// A test starts it with the steps that set the server up, and adds frames, commands and other steps; each
/// frame's moves take the next seed, so the script is the same in every run.
///
/// ```swift
/// var script = ComparisonScript(map: "q3dm7", gameType: 3, settings: [])
/// script.connect()
/// script.command("say_team hello")
/// script.frames(40)
/// let rows = try await PlayerComparison.play(.native, steps: script.steps)
/// ```
struct ComparisonScript {
    /// The script's lines, as ``PlayerComparison/play(_:steps:rewritingRoom:)`` takes them.
    var steps: [String]

    /// The level time of the player's next move, in milliseconds.
    var time: Int

    /// The seed of the next random moves.
    var seed: Int

    /// The players that send moves in each frame, by number, in the order they send.
    var players = [0]

    /// Creates a script that starts with `steps`.
    ///
    /// - Parameters:
    ///   - steps: The first steps.
    ///   - time: The level time of the player's first moves, in milliseconds.
    ///   - seed: The seed of the player's first random moves.
    init(steps: [String], time: Int = 318, seed: Int) {
        self.steps = steps
        self.time = time
        self.seed = seed
    }

    /// Adds server frames of 50 milliseconds.
    ///
    /// - Parameters:
    ///   - count: How many frames.
    ///   - player: Whether the players send three random moves each before each frame.
    mutating func frames(_ count: Int, player: Bool = true) {
        for _ in 0..<count {
            for number in players where player {
                steps.append("playersend\t\(number)\t3\t1\t\(time)\t16\t\(seed)")
                seed += 1
            }
            steps.append("serverframe\t0\t50\t0")
            time += 50
        }
    }

    /// Adds a player's connection, holding every button but use item; the player then sends moves in every frame.
    ///
    /// - Parameters:
    ///   - number: The player's number, which is also its client slot on an empty server.
    ///   - name: Its name.
    ///   - model: Its model.
    ///   - wantsTeamOverlay: Whether its userinfo asks for the team overlay (`teamoverlay 1`), which makes the game
    ///     send it `tinfo` every second while it is on a team.
    mutating func connect(
        _ number: Int = 0, name: String = "Alice", model: String = "sarge", wantsTeamOverlay: Bool = false
    ) {
        var info = "\\\\name\\\\\(name)\\\\rate\\\\25000\\\\snaps\\\\20\\\\model\\\\\(model)\\\\handicap\\\\100"
        if wantsTeamOverlay { info += "\\\\teamoverlay\\\\1" }
        steps += [
            "playerconnect\t\(number)\t\(1001 + number)\t\(info)", "playerbuttons\t\(number)\t-5",
            "playersend\t\(number)\t0\t0\t0\t0\t0", "playerfragments\t\(number)\t\(number)",
            "playersend\t\(number)\t1\t0\t\(time)\t16\t\(number + 1)",
        ]
        if !players.contains(number) { players.append(number) }
    }

    /// Adds a command that a player sends, then a frame for it to arrive.
    ///
    /// - Parameters:
    ///   - text: The command line.
    ///   - number: The player that sends it.
    mutating func command(_ text: String, by number: Int = 0) {
        steps.append("playercommand\t\(number)\t\(text)")
        frames(1)
    }
}
