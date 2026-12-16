// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// Loading a menu's player model and setting what it does (`ui_players.c`).
extension NativeUserInterface {
    /// Loads the models of a weapon for the player model, falling back to the machine gun and then to none
    /// (`UI_PlayerInfo_SetWeapon`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - weapon: The weapon's number.
    func setWeapon(_ player: inout PlayerModel, _ weapon: Int32) {
        player.currentWeapon = weapon
        var weapon = weapon
        while true {
            player.realWeapon = weapon
            player.weaponModel = 0
            player.barrelModel = 0
            player.flashModel = 0
            if weapon == Weapon.none.rawValue { return }
            let item = GameItem.all.dropFirst().first { $0.kind == .weapon && $0.tag == weapon }
            if let item, item.className != nil {
                player.weaponModel = services.registerModel(item.models.first ?? "")
            }
            guard player.weaponModel != 0, let item else {
                weapon = weapon == Weapon.machineGun.rawValue ? Weapon.none.rawValue : Weapon.machineGun.rawValue
                continue
            }
            let worldModel = item.models.first ?? ""
            let stem = String(gameBytes: worldModel.gameBytes.prefix { $0 != UInt8(ascii: ".") })
            let spinning: [Weapon] = [.machineGun, .gauntlet, .bfg]
            if spinning.map(\.rawValue).contains(weapon) {
                player.barrelModel = services.registerModel(stem + "_barrel.md3")
            }
            player.flashModel = services.registerModel(stem + "_flash.md3")
            player.flashLightColour = Self.flashLightColour(weapon)
            return
        }
    }

    /// Returns the colour of a weapon's muzzle flash light (the switch of `UI_PlayerInfo_SetWeapon`).
    ///
    /// - Parameter weapon: The weapon's number.
    /// - Returns: The red, green and blue, from 0 to 1.
    private static func flashLightColour(_ weapon: Int32) -> Vector3 {
        switch Weapon(rawValue: weapon) {
        case .gauntlet, .lightningGun, .plasmaGun, .grapplingHook: Vector3(0.6, 0.6, 1)
        case .machineGun, .shotgun: Vector3(1, 1, 0)
        case .grenadeLauncher: Vector3(1, 0.7, 0.5)
        case .rocketLauncher: Vector3(1, 0.75, 0)
        case .railgun: Vector3(1, 0.5, 0)
        case .bfg: Vector3(1, 0.7, 1)
        default: Vector3(1, 1, 1)
        }
    }

    /// Starts a legs' animation, flipping its toggle bit, and times a jump (`UI_ForceLegsAnim`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The ``Animation`` number.
    static func forceLegsAnimation(_ player: inout PlayerModel, _ animation: Int32) {
        player.legsAnimation = ((player.legsAnimation & Animation.toggleBit) ^ Animation.toggleBit) | animation
        if animation == Animation.legsJump.rawValue {
            player.legsAnimationTimer = jumpTime
        }
    }

    /// Starts the pending legs' animation, or `animation` if none is pending (`UI_SetLegsAnim`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The ``Animation`` number.
    static func setLegsAnimation(_ player: inout PlayerModel, _ animation: Int32) {
        var animation = animation
        if player.pendingLegsAnimation != 0 {
            animation = player.pendingLegsAnimation
            player.pendingLegsAnimation = 0
        }
        forceLegsAnimation(&player, animation)
    }

    /// Starts a torso's animation, flipping its toggle bit, and times a gesture or attack
    /// (`UI_ForceTorsoAnim`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The ``Animation`` number.
    static func forceTorsoAnimation(_ player: inout PlayerModel, _ animation: Int32) {
        player.torsoAnimation = ((player.torsoAnimation & Animation.toggleBit) ^ Animation.toggleBit) | animation
        if animation == Animation.torsoGesture.rawValue {
            player.torsoAnimationTimer = gestureTime
        }
        if animation == Animation.torsoAttack.rawValue || animation == Animation.torsoAttack2.rawValue {
            player.torsoAnimationTimer = attackTime
        }
    }

    /// Starts the pending torso's animation, or `animation` if none is pending (`UI_SetTorsoAnim`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The ``Animation`` number.
    static func setTorsoAnimation(_ player: inout PlayerModel, _ animation: Int32) {
        var animation = animation
        if player.pendingTorsoAnimation != 0 {
            animation = player.pendingTorsoAnimation
            player.pendingTorsoAnimation = 0
        }
        forceTorsoAnimation(&player, animation)
    }

    /// Loads a player model and skin, named as `model/skin` or `model` for the default skin, and holds the
    /// machine gun (`UI_PlayerInfo_SetModel`).
    ///
    /// - Parameters:
    ///   - player: The player model, made afresh.
    ///   - model: The model's and skin's names.
    /// - Throws: `EngineError` when a file is damaged.
    func setPlayerModel(_ player: inout PlayerModel, to model: String) throws(EngineError) {
        player = PlayerModel()
        _ = try registerClientModel(&player, named: model)
        player.weapon = Weapon.machineGun.rawValue
        player.currentWeapon = player.weapon
        player.lastWeapon = player.weapon
        player.pendingWeapon = -1
        player.weaponTimer = 0
        player.isChatting = false
        player.isNewModel = true
        setWeapon(&player, player.weapon)
    }

    /// Loads a player model's three parts, skins and animations (`UI_RegisterClientModelname`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - name: The model's and skin's names, as `model/skin` or `model`.
    /// - Returns: `true` if everything loaded; otherwise, `false` after printing what failed.
    /// - Throws: `EngineError` when a file is damaged.
    func registerClientModel(_ player: inout PlayerModel, named name: String) throws(EngineError) -> Bool {
        player.torsoModel = 0
        player.headModel = 0
        let bytes = Array(name.gameBytes.prefix(Self.pathCapacity - 1))
        guard !bytes.isEmpty else { return false }
        var model = String(gameBytes: bytes)
        var skin = "default"
        if let slash = bytes.firstIndex(of: UInt8(ascii: "/")) {
            skin = String(gameBytes: bytes[(slash + 1)...])
            model = String(gameBytes: bytes[..<slash])
        }
        let folder = "models/players/\(model)/"
        let parts: [(WritableKeyPath<PlayerModel, Int32>, String)] = [
            (\.legsModel, "lower.md3"), (\.torsoModel, "upper.md3"), (\.headModel, "head.md3"),
        ]
        for (part, file) in parts {
            let path = Self.limitedPath(folder + file)
            player[keyPath: part] = services.registerModel(path)
            if player[keyPath: part] == 0 {
                print("Failed to load model file %s\n", .string(path))
                return false
            }
        }
        if !registerClientSkin(&player, model: model, skin: skin),
            !registerClientSkin(&player, model: model, skin: "default")
        {
            print("Failed to load skin file: %s : %s\n", .string(model), .string(skin))
            return false
        }
        let animationPath = Self.limitedPath(folder + "animation.cfg")
        guard try parseAnimationFile(animationPath, into: &player.animations) else {
            print("Failed to load animation file %s\n", .string(animationPath))
            return false
        }
        return true
    }

    /// The size of id's path buffers, the terminating zero included (`MAX_QPATH`).
    static let pathCapacity = 64

    /// Returns a path cut as `Com_sprintf` cuts it into a 64-byte buffer.
    ///
    /// - Parameter path: The path.
    /// - Returns: The path, at most 63 bytes.
    static func limitedPath(_ path: String) -> String {
        String(gameBytes: path.gameBytes.prefix(pathCapacity - 1))
    }

    /// Loads the three skins of a model (`UI_RegisterClientSkin`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - model: The model's name.
    ///   - skin: The skin's name.
    /// - Returns: `true` if all three loaded; otherwise, `false`.
    private func registerClientSkin(_ player: inout PlayerModel, model: String, skin: String) -> Bool {
        player.legsSkin = services.registerSkin(Self.limitedPath("models/players/\(model)/lower_\(skin).skin"))
        player.torsoSkin = services.registerSkin(Self.limitedPath("models/players/\(model)/upper_\(skin).skin"))
        player.headSkin = services.registerSkin(Self.limitedPath("models/players/\(model)/head_\(skin).skin"))
        return player.legsSkin != 0 && player.torsoSkin != 0 && player.headSkin != 0
    }
}
