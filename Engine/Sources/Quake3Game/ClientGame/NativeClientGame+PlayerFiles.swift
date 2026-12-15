// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Returns the first path of a player model's file that exists, trying the team's skin, then the plain
    /// one, then the same in `characters/` (`CG_FindClientModelFile`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - information: The player, whose team picks the colour in team games.
    ///   - capacity: The size of id's buffer for the path, terminating zero included.
    ///   - teamName: A team's folder prefix such as `Stroggs/`, or empty.
    ///   - model: The model's name.
    ///   - skin: The skin's name.
    ///   - base: The part: `lower`, `upper` or `head`.
    ///   - fileExtension: The extension, without its dot.
    /// - Returns: Whether a file exists, and the last path tried.
    func findModelFile(
        for information: ClientInformation, capacity: Int, teamName: String, model: String, skin: String,
        base: String, fileExtension: String
    ) -> (isFound: Bool, path: String) {
        let team = teamColourName(information)
        let isTeamGame = level.gameType >= GameType.team.rawValue
        var path = ""
        for folder in ["", "characters/"] {
            for attempt in 0..<2 {
                let prefix = attempt == 0 && !teamName.isEmpty ? teamName : ""
                path = formatted(
                    capacity: capacity, "models/players/%s%s/%s%s_%s_%s.%s", .string(folder), .string(model),
                    .string(prefix), .string(base), .string(skin), .string(team), .string(fileExtension))
                if services.fileLength(path) > 0 { return (true, path) }
                path = formatted(
                    capacity: capacity, "models/players/%s%s/%s%s_%s.%s", .string(folder), .string(model),
                    .string(prefix), .string(base), .string(isTeamGame ? team : skin), .string(fileExtension))
                if services.fileLength(path) > 0 { return (true, path) }
                if teamName.isEmpty { break }
            }
        }
        return (false, path)
    }

    /// Returns the first path of a player head's file that exists, trying the team's skin, then the plain one,
    /// then the same in `heads/` (`CG_FindClientHeadFile`, `cg_players.c`).
    ///
    /// A head's name that starts with `*` is in `heads/` only.
    ///
    /// - Parameters:
    ///   - information: The player, whose team picks the colour in team games.
    ///   - capacity: The size of id's buffer for the path, terminating zero included.
    ///   - teamName: A team's folder prefix such as `Stroggs/`, or empty.
    ///   - head: The head's name.
    ///   - skin: The head skin's name.
    ///   - base: The part: `head` or `icon`.
    ///   - fileExtension: The extension, without its dot.
    /// - Returns: Whether a file exists, and the last path tried.
    func findHeadFile(
        for information: ClientInformation, capacity: Int, teamName: String, head: String, skin: String,
        base: String, fileExtension: String
    ) -> (isFound: Bool, path: String) {
        let team = teamColourName(information)
        let isTeamGame = level.gameType >= GameType.team.rawValue
        var name = head
        var folders = ["", "heads/"]
        if head.gameBytes.first == UInt8(ascii: "*") {
            name = String(gameBytes: head.gameBytes.dropFirst())
            folders = ["heads/"]
        }
        var path = ""
        for folder in folders {
            for attempt in 0..<2 {
                let prefix = attempt == 0 && !teamName.isEmpty ? teamName : ""
                path = formatted(
                    capacity: capacity, "models/players/%s%s/%s/%s%s_%s.%s", .string(folder), .string(name),
                    .string(skin), .string(prefix), .string(base), .string(team), .string(fileExtension))
                if services.fileLength(path) > 0 { return (true, path) }
                path = formatted(
                    capacity: capacity, "models/players/%s%s/%s%s_%s.%s", .string(folder), .string(name),
                    .string(prefix), .string(base), .string(isTeamGame ? team : skin), .string(fileExtension))
                if services.fileLength(path) > 0 { return (true, path) }
                if teamName.isEmpty { break }
            }
        }
        return (false, path)
    }

    /// Returns the colour a player's skin files are named for: `red` or `blue` in team games, `default`
    /// otherwise.
    ///
    /// - Parameter information: The player.
    /// - Returns: The colour's name.
    private func teamColourName(_ information: ClientInformation) -> String {
        guard level.gameType >= GameType.team.rawValue else { return "default" }
        return information.team == Int32(Team.blue.rawValue) ? "blue" : "red"
    }

    /// Loads a player's three skins, printing each that fails (`CG_RegisterClientSkin`, `cg_players.c`).
    ///
    /// A skin that loaded before keeps its handle when its file is not found this time, as in id.
    ///
    /// - Parameters:
    ///   - information: The player, whose skins are set.
    ///   - teamName: A team's folder prefix, or empty.
    ///   - model: The model's name.
    ///   - skin: The skin's name.
    ///   - head: The head's name.
    ///   - headSkin: The head skin's name.
    /// - Returns: `true` if all three loaded; otherwise, `false`.
    func registerSkins(
        _ information: inout ClientInformation, teamName: String, model: String, skin: String, head: String,
        headSkin: String
    ) -> Bool {
        let capacity = Self.pathCapacity
        var found = findModelFile(
            for: information, capacity: capacity, teamName: teamName, model: model, skin: skin, base: "lower",
            fileExtension: "skin")
        if found.isFound { information.legsSkin = services.registerSkin(found.path) }
        if information.legsSkin == 0 { print("Leg skin load failure: %s\n", .string(found.path)) }
        found = findModelFile(
            for: information, capacity: capacity, teamName: teamName, model: model, skin: skin, base: "upper",
            fileExtension: "skin")
        if found.isFound { information.torsoSkin = services.registerSkin(found.path) }
        if information.torsoSkin == 0 { print("Torso skin load failure: %s\n", .string(found.path)) }
        found = findHeadFile(
            for: information, capacity: capacity, teamName: teamName, head: head, skin: headSkin, base: "head",
            fileExtension: "skin")
        if found.isFound { information.headSkin = services.registerSkin(found.path) }
        if information.headSkin == 0 { print("Head skin load failure: %s\n", .string(found.path)) }
        return information.legsSkin != 0 && information.torsoSkin != 0 && information.headSkin != 0
    }

    /// Reads a colour from a player's `c1` or `c2` value: bits 4, 2 and 1 of 1 to 7 are red, green and blue;
    /// anything else is white (`CG_ColorFromString`, `cg_players.c`).
    ///
    /// - Parameter text: The value.
    /// - Returns: The colour.
    static func colour(from text: String) -> Vector3 {
        let value = text.bytecodeInteger
        if value < 1 || value > 7 { return Vector3(1, 1, 1) }
        return Vector3(value & 4 != 0 ? 1 : 0, value & 2 != 0 ? 1 : 0, value & 1 != 0 ? 1 : 0)
    }

    /// The player's own sounds, in the order of ``ClientInformation/sounds`` (`cg_customSoundNames`).
    static let customSoundNames = [
        "*death1.wav", "*death2.wav", "*death3.wav", "*jump1.wav", "*pain25_1.wav", "*pain50_1.wav", "*pain75_1.wav",
        "*pain100_1.wav", "*falling1.wav", "*gasp.wav", "*drown.wav", "*fall1.wav", "*taunt.wav",
    ]

    /// Returns a sound for a player: one of their own for a name starting with `*`, or any sound by its path
    /// (`CG_CustomSound`, `cg_players.c`).
    ///
    /// - Parameters:
    ///   - client: The player's client number; out of range means client 0.
    ///   - name: The sound's name.
    /// - Returns: The sound's handle.
    /// - Throws: `EngineError.drop(_:)` for a `*` name that isn't one of ``customSoundNames``.
    func customSound(client: Int32, name: String) throws(EngineError) -> Int32 {
        guard name.gameBytes.first == UInt8(ascii: "*") else { return try sound(name) }
        let number = (0..<Int32(Self.clientCount)).contains(client) ? Int(client) : 0
        guard let index = Self.customSoundNames.firstIndex(of: name) else {
            throw error("Unknown custom sound: %s", .string(name))
        }
        return level.clients[number].sounds[index]
    }
}
