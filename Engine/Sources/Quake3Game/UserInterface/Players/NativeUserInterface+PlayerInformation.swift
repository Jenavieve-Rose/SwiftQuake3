// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3FileSystem
import Quake3Foundation

/// Reading a player model's animations and telling it what to do (`ui_players.c`).
extension NativeUserInterface {
    /// Reads a model's `animation.cfg`: optional settings, then four numbers for each animation
    /// (`UI_ParseAnimationFile`).
    ///
    /// Unlike the cgame's, this reads every animation the same way, so a file that stops early gives the rest
    /// zero frames at one frame a second, as `COM_Parse` returns empty words at the end.
    ///
    /// - Parameters:
    ///   - path: The file's path.
    ///   - animations: The animations, by ``Animation`` number; all are cleared first.
    /// - Returns: `true` if the file was read; otherwise, `false`.
    /// - Throws: `EngineError` when the file is damaged.
    func parseAnimationFile(_ path: String, into animations: inout [AnimationRange]) throws(EngineError) -> Bool {
        animations = [AnimationRange](repeating: AnimationRange(), count: animations.count)
        guard let file = try services.openFile(path, mode: .reading) else { return false }
        guard file.length > 0 else {
            services.closeFile(file.handle)
            return false
        }
        if file.length >= Self.animationFileCapacity - 1 {
            print("File %s too long\n", .string(path))
            return false
        }
        let text = try services.readFile(file.length, from: file.handle)
        services.closeFile(file.handle)
        var tokenizer = ScriptTokenizer(bytes: Array(text.prefix { $0 != 0 }))
        while true {
            let before = tokenizer
            let token = tokenizer.next() ?? ""
            // id's `COM_Parse` never returns NULL, so a file with no numbers would loop forever there.
            if token.isEmpty, tokenizer.isAtEnd { break }
            if token.matchesIgnoringCase("footsteps") || token.matchesIgnoringCase("sex") {
                _ = tokenizer.next()
                continue
            }
            if token.matchesIgnoringCase("headoffset") {
                for _ in 0..<3 { _ = tokenizer.next() }
                continue
            }
            if let first = token.gameBytes.first, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) {
                tokenizer = before
                break
            }
            print("unknown token '%s' is %s\n", .string(token), .string(path))
        }
        let walkCrouched = Int(Animation.legsWalkCrouched.rawValue)
        let gesture = Int(Animation.torsoGesture.rawValue)
        var skip: Int32 = 0
        for index in animations.indices {
            animations[index].firstFrame = (tokenizer.next() ?? "").bytecodeInteger
            if index == walkCrouched {
                skip = animations[walkCrouched].firstFrame - animations[gesture].firstFrame
            }
            if index >= walkCrouched {
                animations[index].firstFrame -= skip
            }
            animations[index].frameCount = (tokenizer.next() ?? "").bytecodeInteger
            animations[index].loopFrameCount = (tokenizer.next() ?? "").bytecodeInteger
            var framesPerSecond = (tokenizer.next() ?? "").bytecodeFloat
            if framesPerSecond == 0 { framesPerSecond = 1 }
            animations[index].frameLerp = Int32(truncating: 1000 / framesPerSecond)
            animations[index].initialLerp = Int32(truncating: 1000 / framesPerSecond)
        }
        return true
    }

    /// Tells a player model what to do: its animations, where it looks and walks, its weapon and whether it
    /// chats (`UI_PlayerInfo_SetInfo`).
    ///
    /// A new model starts its animations at once; otherwise a change waits for a jump, a landing or a weapon
    /// change to end, and a new weapon is taken after a quarter of a second.
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - legsAnimation: The legs' ``Animation`` number.
    ///   - torsoAnimation: The torso's ``Animation`` number.
    ///   - viewAngles: Where the head looks.
    ///   - moveAngles: Where the legs walk.
    ///   - weapon: The weapon's number, or -1 to keep the one chosen.
    ///   - isChatting: Whether a chat balloon shows.
    mutating func setPlayerInformation(
        _ player: inout PlayerModel, legsAnimation: Int32, torsoAnimation: Int32, viewAngles: Vector3,
        moveAngles: Vector3, weapon: Int32, isChatting: Bool
    ) {
        player.isChatting = isChatting
        player.viewAngles = viewAngles
        player.moveAngles = moveAngles
        if player.isNewModel {
            player.isNewModel = false
            jumpHeight = 0
            player.pendingLegsAnimation = 0
            Self.forceLegsAnimation(&player, legsAnimation)
            player.legs.yawAngle = viewAngles.y
            player.legs.isYawing = false
            player.pendingTorsoAnimation = 0
            Self.forceTorsoAnimation(&player, torsoAnimation)
            player.torso.yawAngle = viewAngles.y
            player.torso.isYawing = false
            if weapon != -1 {
                player.weapon = weapon
                player.currentWeapon = weapon
                player.lastWeapon = weapon
                player.pendingWeapon = -1
                player.weaponTimer = 0
                setWeapon(&player, player.weapon)
            }
            return
        }
        if weapon == -1 {
            player.pendingWeapon = -1
            player.weaponTimer = 0
        } else if weapon != Weapon.none.rawValue {
            player.pendingWeapon = weapon
            player.weaponTimer = playerTime &+ Self.weaponDelay
        }
        let held = player.lastWeapon
        player.weapon = held
        let death = Animation.death1.rawValue
        if torsoAnimation == death || legsAnimation == death {
            player.weapon = Weapon.none.rawValue
            player.currentWeapon = Weapon.none.rawValue
            setWeapon(&player, player.weapon)
            jumpHeight = 0
            player.pendingLegsAnimation = 0
            Self.forceLegsAnimation(&player, death)
            player.pendingTorsoAnimation = 0
            Self.forceTorsoAnimation(&player, death)
            return
        }
        setLegs(&player, legsAnimation)
        setTorso(&player, torsoAnimation, weapon: held)
    }

    /// Starts or queues the legs' animation of ``setPlayerInformation(_:legsAnimation:torsoAnimation:viewAngles:moveAngles:weapon:isChatting:)``.
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The legs' ``Animation`` number.
    private mutating func setLegs(_ player: inout PlayerModel, _ animation: Int32) {
        let current = player.legsAnimation & ~Animation.toggleBit
        let jump = Animation.legsJump.rawValue
        if animation != jump, current == jump || current == Animation.legsLand.rawValue {
            player.pendingLegsAnimation = animation
        } else if animation != current {
            jumpHeight = 0
            player.pendingLegsAnimation = 0
            Self.forceLegsAnimation(&player, animation)
        }
    }

    /// Starts or queues the torso's animation, standing and attacking as the weapon holds
    /// (the end of `UI_PlayerInfo_SetInfo`).
    ///
    /// - Parameters:
    ///   - player: The player model.
    ///   - animation: The torso's ``Animation`` number.
    ///   - weapon: The weapon chosen last.
    private func setTorso(_ player: inout PlayerModel, _ animation: Int32, weapon: Int32) {
        var animation = animation
        let isUnarmed = weapon == Weapon.none.rawValue || weapon == Weapon.gauntlet.rawValue
        if animation == Animation.torsoStand.rawValue || animation == Animation.torsoStand2.rawValue {
            animation = isUnarmed ? Animation.torsoStand2.rawValue : Animation.torsoStand.rawValue
        }
        if animation == Animation.torsoAttack.rawValue || animation == Animation.torsoAttack2.rawValue {
            animation = isUnarmed ? Animation.torsoAttack2.rawValue : Animation.torsoAttack.rawValue
            player.muzzleFlashTime = playerTime &+ Self.muzzleFlashDuration
        }
        let current = player.torsoAnimation & ~Animation.toggleBit
        let isChanging = current == Animation.torsoRaise.rawValue || current == Animation.torsoDrop.rawValue
        let isTimed = current == Animation.torsoGesture.rawValue || current == Animation.torsoAttack.rawValue
        if weapon != player.currentWeapon || isChanging {
            player.pendingTorsoAnimation = animation
        } else if isTimed, animation != current {
            player.pendingTorsoAnimation = animation
        } else if animation != current {
            player.pendingTorsoAnimation = 0
            Self.forceTorsoAnimation(&player, animation)
        }
    }
}
