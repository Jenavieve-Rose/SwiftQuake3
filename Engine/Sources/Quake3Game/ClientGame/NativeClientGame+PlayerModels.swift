// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeClientGame {
    /// Loads a player's models, skins, animations and icon, printing what fails
    /// (`CG_RegisterClientModelname`, `cg_players.c`).
    ///
    /// Each model is tried in `models/players`, then `characters`; a head also in `heads`. When the skins fail
    /// with a team's prefix, the default team's are tried.
    ///
    /// - Parameters:
    ///   - information: The player, whose handles and animations are set.
    ///   - model: The model's name.
    ///   - skin: The skin's name.
    ///   - head: The head's name, or empty for the model's own.
    ///   - headSkin: The head skin's name.
    ///   - teamName: A team's folder prefix, or empty.
    /// - Returns: `true` if everything loaded; otherwise, `false`.
    /// - Throws: `EngineError` when an animation file can't be read.
    func registerModel(
        _ information: inout ClientInformation, model: String, skin: String, head: String, headSkin: String,
        teamName: String
    ) throws(EngineError) -> Bool {
        let capacity = Self.pathCapacity * 2
        let headName = head.isEmpty ? model : head
        let legs = loadPart("lower", model: model, capacity: capacity)
        information.legsModel = legs ?? 0
        guard legs != nil else { return false }
        let torso = loadPart("upper", model: model, capacity: capacity)
        information.torsoModel = torso ?? 0
        guard torso != nil else { return false }

        let headBytes = head.gameBytes
        var path: String
        if headName.gameBytes.first == UInt8(ascii: "*") {
            let bare = String(gameBytes: headBytes.dropFirst())
            path = formatted(capacity: capacity, "models/players/heads/%s/%s.md3", .string(bare), .string(bare))
        } else {
            path = formatted(capacity: capacity, "models/players/%s/head.md3", .string(headName))
        }
        information.headModel = services.registerModel(path)
        if information.headModel == 0, headName.gameBytes.first != UInt8(ascii: "*") {
            path = formatted(capacity: capacity, "models/players/heads/%s/%s.md3", .string(head), .string(head))
            information.headModel = services.registerModel(path)
        }
        if information.headModel == 0 {
            print("Failed to load model file %s\n", .string(path))
            return false
        }

        if !registerSkins(
            &information, teamName: teamName, model: model, skin: skin, head: headName, headSkin: headSkin)
        {
            guard !teamName.isEmpty else {
                print(
                    "Failed to load skin file: %s : %s, %s : %s\n", .string(model), .string(skin),
                    .string(headName), .string(headSkin))
                return false
            }
            print(
                "Failed to load skin file: %s : %s : %s, %s : %s\n", .string(teamName), .string(model),
                .string(skin), .string(headName), .string(headSkin))
            let isBlue = information.team == Int32(Team.blue.rawValue)
            let newTeam = formatted(capacity: capacity, "%s/", .string(isBlue ? Self.blueTeamName : Self.redTeamName))
            if !registerSkins(
                &information, teamName: newTeam, model: model, skin: skin, head: headName, headSkin: headSkin)
            {
                print(
                    "Failed to load skin file: %s : %s : %s, %s : %s\n", .string(newTeam), .string(model),
                    .string(skin), .string(headName), .string(headSkin))
                return false
            }
        }

        path = formatted(capacity: capacity, "models/players/%s/animation.cfg", .string(model))
        if try !parseAnimationFile(path, into: &information) {
            path = formatted(capacity: capacity, "models/players/characters/%s/animation.cfg", .string(model))
            if try !parseAnimationFile(path, into: &information) {
                print("Failed to load animation file %s\n", .string(path))
                return false
            }
        }

        var icon = findHeadFile(
            for: information, capacity: capacity, teamName: teamName, head: headName, skin: headSkin, base: "icon",
            fileExtension: "skin")
        if !icon.isFound {
            icon = findHeadFile(
                for: information, capacity: capacity, teamName: teamName, head: headName, skin: headSkin,
                base: "icon", fileExtension: "tga")
        }
        if icon.isFound {
            information.modelIcon = shader(icon.path, hasMipmaps: false)
        }
        return information.modelIcon != 0
    }

    /// Loads a player model's part from `models/players`, then `characters`, printing a failure.
    ///
    /// - Parameters:
    ///   - part: `lower` or `upper`.
    ///   - model: The model's name.
    ///   - capacity: The size of id's buffer for the path.
    /// - Returns: The model's handle, or `nil` when neither loads.
    private func loadPart(_ part: String, model: String, capacity: Int) -> Int32? {
        let path = formatted(capacity: capacity, "models/players/%s/%s.md3", .string(model), .string(part))
        let handle = services.registerModel(path)
        if handle != 0 { return handle }
        let fallback = formatted(
            capacity: capacity, "models/players/characters/%s/%s.md3", .string(model), .string(part))
        let second = services.registerModel(fallback)
        if second != 0 { return second }
        print("Failed to load model file %s\n", .string(fallback))
        return nil
    }

    /// The team folder prefix the red team's skins fall back to (`DEFAULT_REDTEAM_NAME`, `cg_local.h`).
    static let redTeamName = "Stroggs"

    /// The team folder prefix the blue team's skins fall back to (`DEFAULT_BLUETEAM_NAME`, `cg_local.h`).
    static let blueTeamName = "Pagans"
}
