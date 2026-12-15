// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Collision
import Quake3Foundation
import Quake3Networking

extension NativeClientGame {
    /// Returns a rank as a place, such as `^41st^7` or `Tied for 12th` (`CG_PlaceString`, `cg_event.c`).
    ///
    /// ```swift
    /// let place = Self.placeString(rank: 0x4000 | 2)   // "Tied for ^12nd^7"
    /// ```
    ///
    /// - Parameter rank: The rank from 1, with `RANK_TIED_FLAG` when tied.
    /// - Returns: The place, at most 63 bytes.
    static func placeString(rank: Int32) -> String {
        var rank = rank
        var prefix = ""
        if rank & rankTiedFlag != 0 {
            rank &= ~rankTiedFlag
            prefix = "Tied for "
        }
        let place: String
        switch rank {
        case 1: place = "^41st^7"
        case 2: place = "^12nd^7"
        case 3: place = "^33rd^7"
        case 11, 12, 13: place = "\(rank)th"
        default:
            switch rank % 10 {
            case 1: place = QVMFormat.format("%ist", arguments: [.integer(rank)])
            case 2: place = QVMFormat.format("%ind", arguments: [.integer(rank)])
            case 3: place = QVMFormat.format("%ird", arguments: [.integer(rank)])
            default: place = QVMFormat.format("%ith", arguments: [.integer(rank)])
            }
        }
        return limited(prefix + place, to: 64)
    }

    /// Prints who died and how, and tells the killer their place (`CG_Obituary`, `cg_event.c`).
    ///
    /// - Parameter state: The obituary event: the victim, the killer and the means of death.
    /// - Throws: `EngineError.drop(_:)` when the victim is out of range.
    mutating func obituary(_ state: EntityState) throws(EngineError) {
        let target = state.otherEntity
        var attacker = state.otherEntity2
        let means = MethodOfDeath(rawValue: state.eventParameter)
        guard target >= 0, target < Int32(Self.clientCount) else { throw error("CG_Obituary: target out of range") }
        let information = level.clients[Int(target)]
        var attackerInformation: String?
        if attacker < 0 || attacker >= Int32(Self.clientCount) {
            attacker = GameRules.worldEntity
        } else {
            attackerInformation = configurationString(GameConfigurationStrings.players + Int(attacker))
        }
        let targetInformation = configurationString(GameConfigurationStrings.players + Int(target))
        let targetName = Self.limited(Self.value(of: "n", in: targetInformation), to: 30) + "^7"
        var message = Self.environmentMessage(means)
        if attacker == target { message = Self.suicideMessage(means, gender: information.gender) }
        if let message {
            print("%s %s.\n", .string(targetName), .string(message))
            return
        }
        guard let player = view.snapshot?.player else { return }
        if attacker == player.clientNumber {
            let text =
                level.gameType < GameType.team.rawValue
                ? QVMFormat.format(
                    "You fragged %s\n%s place with %i",
                    arguments: [
                        .string(targetName), .string(Self.placeString(rank: player[.rank] + 1)),
                        .integer(player[.score]),
                    ])
                : QVMFormat.format("You fragged %s", arguments: [.string(targetName)])
            centrePrint(text, y: Self.obituaryLine, characterWidth: Self.bigCharacterSize)
        }
        var attackerName = "noname"
        if let attackerInformation {
            attackerName = Self.limited(Self.value(of: "n", in: attackerInformation), to: 30) + "^7"
            if target == player.clientNumber { screen.killerName = Self.limited(attackerName, to: 32) }
        } else {
            attacker = GameRules.worldEntity
        }
        if attacker != GameRules.worldEntity {
            let (verb, suffix) = Self.killMessage(means)
            print("%s %s %s%s\n", .string(targetName), .string(verb), .string(attackerName), .string(suffix))
            return
        }
        print("%s died.\n", .string(targetName))
    }

    /// Returns the message for a death the world caused, or `nil` for a death by a weapon.
    ///
    /// - Parameter means: The means of death, or `nil` for a number none has.
    /// - Returns: The message.
    private static func environmentMessage(_ means: MethodOfDeath?) -> String? {
        switch means {
        case .suicide: "suicides"
        case .falling: "cratered"
        case .crush: "was squished"
        case .water: "sank like a rock"
        case .slime: "melted"
        case .lava: "does a back flip into the lava"
        case .targetLaser: "saw the light"
        case .triggerHurt: "was in the wrong place"
        default: nil
        }
    }

    /// Returns the message for a player who killed themself, by their model's gender.
    ///
    /// - Parameters:
    ///   - means: The means of death.
    ///   - gender: 0 for male, 1 for female, 2 for neuter.
    /// - Returns: The message.
    private static func suicideMessage(_ means: MethodOfDeath?, gender: Int32) -> String {
        let (own, self_) = gender == 1 ? ("her", "herself") : gender == 2 ? ("its", "itself") : ("his", "himself")
        switch means {
        case .grenadeSplash: return "tripped on \(own) own grenade"
        case .rocketSplash: return "blew \(self_) up"
        case .plasmaSplash: return "melted \(self_)"
        case .bfgSplash: return "should have used a smaller gun"
        default: return "killed \(self_)"
        }
    }

    /// Returns the words around the killer's name for a kill by another player.
    ///
    /// - Parameter means: The means of death.
    /// - Returns: The words before the name, and those after it.
    private static func killMessage(_ means: MethodOfDeath?) -> (String, String) {
        switch means {
        case .grapple: ("was caught by", "")
        case .gauntlet: ("was pummeled by", "")
        case .machineGun: ("was machinegunned by", "")
        case .shotgun: ("was gunned down by", "")
        case .grenade: ("ate", "'s grenade")
        case .grenadeSplash: ("was shredded by", "'s shrapnel")
        case .rocket: ("ate", "'s rocket")
        case .rocketSplash: ("almost dodged", "'s rocket")
        case .plasma, .plasmaSplash: ("was melted by", "'s plasmagun")
        case .railgun: ("was railed by", "")
        case .lightning: ("was electrocuted by", "")
        case .bfg, .bfgSplash: ("was blasted by", "'s BFG")
        case .telefrag: ("tried to invade", "'s personal space")
        default: ("was killed by", "")
        }
    }

    /// Plays the sound of a held item's use, and tells the user what they used
    /// (`CG_UseItem`, `cg_event.c`).
    ///
    /// - Parameter slot: The user's slot in ``entities``.
    /// - Throws: `EngineError.drop(_:)` when the held item isn't in the base game's list.
    mutating func useItem(slot: Int) throws(EngineError) {
        let state = entities[slot].currentState
        var item = (state.event & ~EntityEvent.sequenceBits) - EntityEvent.useItem0.rawValue
        if item < 0 || item > Self.holdableCount { item = 0 }
        if state.number == view.snapshot?.player.clientNumber {
            if item == 0 {
                centrePrint("No item to use", y: Self.obituaryLine, characterWidth: Self.bigCharacterSize)
            } else {
                guard let holdable = HoldableItem(rawValue: item), let index = GameItem.index(holding: holdable) else {
                    throw error("HoldableItem not found")
                }
                let name = GameItem.all[index].pickupName ?? ""
                centrePrint(
                    QVMFormat.format("Use %s", arguments: [.string(name)]), y: Self.obituaryLine,
                    characterWidth: Self.bigCharacterSize)
            }
        }
        let sounds = level.media.sounds
        switch HoldableItem(rawValue: item) {
        case .teleporter: break
        case .medkit:
            let client = state.clientNumber
            if client >= 0, client < Int32(Self.clientCount) { level.clients[Int(client)].medkitUsageTime = view.time }
            services.startSound(sounds.medkitSound, at: nil, entity: state.number, channel: SoundChannel.body.rawValue)
        default:
            services.startSound(
                sounds.useNothingSound, at: nil, entity: state.number, channel: SoundChannel.body.rawValue)
        }
    }

    /// Shows a picked-up item and switches to a picked-up weapon when `cg_autoswitch` is on
    /// (`CG_ItemPickup`, `cg_event.c`).
    ///
    /// - Parameter index: The item's index in `GameItem.all`.
    private mutating func itemPickup(_ index: Int) {
        screen.itemPickup = Int32(index)
        screen.itemPickupTime = view.time
        screen.itemPickupBlendTime = view.time
        let item = GameItem.all[index]
        if item.kind == .weapon, variable(.autoSwitch).integer != 0, item.tag != Weapon.machineGun.rawValue {
            screen.weaponSelectTime = view.time
            view.weaponSelect = item.tag
        }
    }

    /// Plays an item pickup's sound and, for the local player, shows it (`EV_ITEM_PICKUP` and
    /// `EV_GLOBAL_ITEM_PICKUP`, `cg_event.c`).
    ///
    /// - Parameters:
    ///   - state: The event.
    ///   - isGlobal: A Boolean value that indicates whether everyone hears it, at the local player.
    /// - Throws: `EngineError` when the sound can't be registered.
    mutating func pickupEvent(_ state: EntityState, isGlobal: Bool) throws(EngineError) {
        let index = Int(state.eventParameter)
        guard index >= 1, index < GameItem.all.count else { return }
        let item = GameItem.all[index]
        let player = view.snapshot?.player.clientNumber ?? 0
        let channel = SoundChannel.automatic.rawValue
        if isGlobal {
            if let name = item.pickupSound {
                services.startSound(try sound(name), at: nil, entity: player, channel: channel)
            }
        } else if item.kind == .powerup || item.kind == .team {
            services.startSound(level.media.sounds.megaHealthSound, at: nil, entity: state.number, channel: channel)
        } else if item.kind != .persistentPowerup {
            services.startSound(try sound(item.pickupSound ?? ""), at: nil, entity: state.number, channel: channel)
        }
        if state.number == player { itemPickup(index) }
    }

    /// Plays a player's pain sound, at most every half second, by how hurt they are
    /// (`CG_PainEvent`, `cg_event.c`).
    ///
    /// - Parameters:
    ///   - slot: The player's slot in ``entities``.
    ///   - health: The player's health after the hurt.
    /// - Throws: `EngineError.drop(_:)` when the player's model has no such sound.
    mutating func painEvent(slot: Int, health: Int32) throws(EngineError) {
        if view.time - entities[slot].player.painTime < 500 { return }
        let name =
            health < 25
            ? "*pain25_1.wav" : health < 50 ? "*pain50_1.wav" : health < 75 ? "*pain75_1.wav" : "*pain100_1.wav"
        let number = entities[slot].currentState.number
        services.startSound(
            try customSound(client: number, name: name), at: nil, entity: number, channel: SoundChannel.voice.rawValue)
        entities[slot].player.painTime = view.time
        entities[slot].player.painDirection ^= 1
    }

    /// The height of the line where kills, item uses and `cp` messages are announced (`SCREEN_HEIGHT * 0.30`).
    ///
    /// The compiler folds `480 * 0.30` in double precision, to 143.99999999999997, and truncates it to an `int`, so
    /// the bytecode passes 143, not 144.
    static let obituaryLine: Int32 = 143

    /// The number of held items, the last number `CG_UseItem` accepts (`HI_NUM_HOLDABLE`).
    static let holdableCount: Int32 = 6
}
