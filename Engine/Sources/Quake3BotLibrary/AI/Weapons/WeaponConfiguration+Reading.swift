// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_ai_weap.c (`weaponinfo_fields`, `projectileinfo_fields`, `LoadWeaponConfig`)

import Quake3Foundation

extension WeaponConfiguration {
    /// The fields of a `weaponinfo` block (`weaponinfo_fields`).
    static let weaponDefinition = StructureDefinition<WeaponInformation>(fields: [
        .integer("number", \.number),
        .string("name", \.name),
        .integer("level", \.level),
        .string("model", \.model),
        .integer("weaponindex", \.weaponIndex),
        .integer("flags", \.flags.rawValueField),
        .string("projectile", \.projectileName),
        .integer("numprojectiles", \.projectileCount),
        .float("hspread", \.horizontalSpread),
        .float("vspread", \.verticalSpread),
        .float("speed", \.speed),
        .float("acceleration", \.acceleration),
        .vector("recoil", \.recoil),
        .vector("offset", \.offset),
        .vector("angleoffset", \.angleOffset),
        .float("extrazvelocity", \.extraUpwardSpeed),
        .integer("ammoamount", \.ammoAmount),
        .integer("ammoindex", \.ammoIndex),
        .float("activate", \.activateTime),
        .float("reload", \.reloadTime),
        .float("spinup", \.spinUpTime),
        .float("spindown", \.spinDownTime),
    ])

    /// The fields of a `projectileinfo` block (`projectileinfo_fields`).
    ///
    /// id gave `model` the offset of the weapon's model (`WEAPON_OFS`), 88 bytes into a projectile, where the
    /// projectile's model starts at 80: the text lands 8 bytes into the model, whose first byte stays zero, and
    /// `ReadString`'s 80 padded bytes run over `flags` and `gravity`. ``projectileModel`` repeats that.
    static let projectileDefinition = StructureDefinition<ProjectileInformation>(fields: [
        .string("name", \.name),
        StructureField(name: "model", kind: .string) { projectile, _, value in
            if case .string(let text) = value { projectileModel(text, into: &projectile) }
        },
        .integer("flags", \.flags.rawValueField),
        .float("gravity", \.gravity),
        .integer("damage", \.damage),
        .float("radius", \.radius),
        .integer("visdamage", \.visibleDamage),
        .integer("damagetype", \.damageType.rawValueField),
        .integer("healthinc", \.healthIncrease),
        .float("push", \.push),
        .float("detonation", \.detonation),
        .float("bounce", \.bounce),
        .float("bouncefric", \.bounceFriction),
        .float("bouncestop", \.bounceStop),
    ])

    /// Stores a projectile's `model` text where id's misplaced field put it.
    ///
    /// The 80 bytes `ReadString` writes at offset 88 leave the model empty and fill `flags` (offset 160) and
    /// `gravity` (164) with bytes 72 to 79 of the zero-padded text, the last of them always zero.
    ///
    /// - Parameters:
    ///   - text: The text read, at most 79 bytes.
    ///   - projectile: The projectile being read.
    static func projectileModel(_ text: String, into projectile: inout ProjectileInformation) {
        var bytes = Array(text.gameBytes.prefix(79))
        bytes += [UInt8](repeating: 0, count: 80 - bytes.count)
        let word = { (start: Int) in (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[start + $1]) << ($1 * 8) } }
        projectile.flags = ProjectileFlags(rawValue: Int32(bitPattern: word(72)))
        projectile.gravity = Float(bitPattern: word(76))
    }

    /// Reads the weapon configuration file (`LoadWeaponConfig`).
    ///
    /// The file holds `weaponinfo` and `projectileinfo` blocks in any order. Every valid weapon must have a name
    /// and a projectile the file defines; the projectile is copied into the weapon.
    ///
    /// ```swift
    /// let configuration = WeaponConfiguration.load(
    ///     "weapons.c", weaponCount: 32, projectileCount: 32, precompiler: precompiler, print: world.print)
    /// ```
    ///
    /// - Parameters:
    ///   - file: The file's path below `botfiles`.
    ///   - weaponCount: The number of weapon numbers (`max_weaponinfo`).
    ///   - projectileCount: The most projectiles (`max_projectileinfo`).
    ///   - precompiler: The precompiler, whose base folder is set to `botfiles`.
    ///   - print: Prints a message, in the order id prints it.
    /// - Returns: The configuration, or `nil` when the file can't be read or is wrong.
    static func load(
        _ file: String, weaponCount: Int, projectileCount: Int, precompiler: inout Precompiler,
        print: (BotPrintKind, String) -> Void
    ) -> WeaponConfiguration? {
        precompiler.environment.baseFolder = "botfiles"
        guard var source = precompiler.loadSource(file) else {
            print(.error, "counldn't load \(file)\n")
            return nil
        }
        func flush(_ source: inout PrecompilerSource) {
            for message in source.takeMessages() { print(message.kind, message.text) }
        }
        var configuration = WeaponConfiguration(weaponCount: weaponCount)
        var token = ScriptToken()
        while source.readToken(into: &token) {
            if token.text == "weaponinfo" {
                var weapon = WeaponInformation()
                guard source.readStructure(weaponDefinition, into: &weapon) else {
                    flush(&source)
                    return nil
                }
                flush(&source)
                guard weapon.number >= 0 && Int(weapon.number) < weaponCount else {
                    print(.error, "weapon info number \(weapon.number) out of range in \(file)\n")
                    return nil
                }
                weapon.isValid = true
                configuration.weapons[Int(weapon.number)] = weapon
            } else if token.text == "projectileinfo" {
                flush(&source)
                guard configuration.projectiles.count < projectileCount else {
                    print(.error, "more than \(projectileCount) projectiles defined in \(file)\n")
                    return nil
                }
                var projectile = ProjectileInformation()
                guard source.readStructure(projectileDefinition, into: &projectile) else {
                    flush(&source)
                    return nil
                }
                configuration.projectiles.append(projectile)
            } else {
                flush(&source)
                print(.error, "unknown definition \(token.text) in \(file)\n")
                return nil
            }
        }
        flush(&source)
        guard configuration.attachProjectiles(file: file, print: print) else { return nil }
        if weaponCount == 0 { print(.warning, "no weapon info loaded\n") }
        print(.message, "loaded \(file)\n")
        return configuration
    }

    /// Checks every valid weapon's name and copies its projectile into it (the fix-up loop of
    /// `LoadWeaponConfig`).
    ///
    /// - Parameters:
    ///   - file: The file's path, for messages.
    ///   - print: Prints a message.
    /// - Returns: `true` if every valid weapon has a name and a known projectile; otherwise, `false`.
    private mutating func attachProjectiles(file: String, print: (BotPrintKind, String) -> Void) -> Bool {
        for index in weapons.indices where weapons[index].isValid {
            guard !weapons[index].name.isEmpty else {
                print(.error, "weapon \(index) has no name in \(file)\n")
                return false
            }
            guard !weapons[index].projectileName.isEmpty else {
                print(.error, "weapon \(weapons[index].name) has no projectile in \(file)\n")
                return false
            }
            guard let projectile = projectiles.first(where: { $0.name == weapons[index].projectileName }) else {
                print(.error, "weapon \(weapons[index].name) uses undefined projectile in \(file)\n")
                return false
            }
            weapons[index].projectile = projectile
        }
        return true
    }
}

extension WeaponFlags {
    /// The flags as the integer a structure field stores.
    var rawValueField: Int32 {
        get { rawValue }
        set { self = WeaponFlags(rawValue: newValue) }
    }
}

extension ProjectileFlags {
    /// The flags as the integer a structure field stores.
    var rawValueField: Int32 {
        get { rawValue }
        set { self = ProjectileFlags(rawValue: newValue) }
    }
}

extension ProjectileDamageType {
    /// The flags as the integer a structure field stores.
    var rawValueField: Int32 {
        get { rawValue }
        set { self = ProjectileDamageType(rawValue: newValue) }
    }
}
