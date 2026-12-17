// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: the headers each structure names; offsets from `Reference/botlayouts.py`

extension BotMemoryLayout {
    /// A projectile's description, inside `weaponinfo_t` (`projectileinfo_t`, `be_ai_weap.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.Projectile.name)
    /// ```
    enum Projectile {
        /// The structure's size in bytes.
        static let size = 208

        /// The offset of `name`: its name, 80 bytes of text.
        static let name = 0

        /// The offset of `model`: its model, 80 bytes of text.
        static let model = 80

        /// The offset of `flags`: its flags, an integer.
        static let flags = 160

        /// The offset of `gravity`: the share of gravity it feels, a float.
        static let gravity = 164

        /// The offset of `damage`: its damage, an integer.
        static let damage = 168

        /// The offset of `radius`: its splash radius, a float.
        static let radius = 172

        /// The offset of `visdamage`: its damage as it looks, an integer.
        static let visibleDamage = 176

        /// The offset of `damagetype`: its kind of damage, an integer.
        static let damageType = 180

        /// The offset of `healthinc`: the health it gives, an integer.
        static let healthIncrease = 184

        /// The offset of `push`: how hard it pushes, a float.
        static let push = 188

        /// The offset of `detonation`: the seconds until it goes off, a float.
        static let detonation = 192

        /// The offset of `bounce`: how much it bounces, a float.
        static let bounce = 196

        /// The offset of `bouncefric`: its friction when it bounces, a float.
        static let bounceFriction = 200

        /// The offset of `bouncestop`: the speed below which it stops bouncing, a float.
        static let bounceStop = 204
    }

    /// A weapon's description, which `BOTLIB_AI_GET_WEAPON_INFO` writes (`weaponinfo_t`, `be_ai_weap.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.WeaponInformation.valid)
    /// ```
    enum WeaponInformation {
        /// The structure's size in bytes.
        static let size = 552

        /// The offset of `valid`: whether the description is valid, an integer.
        static let valid = 0

        /// The offset of `number`: the weapon's number, an integer.
        static let number = 4

        /// The offset of `name`: its name, 80 bytes of text.
        static let name = 8

        /// The offset of `model`: its model, 80 bytes of text.
        static let model = 88

        /// The offset of `level`: its level, an integer.
        static let level = 168

        /// The offset of `weaponindex`: its index, an integer.
        static let weaponIndex = 172

        /// The offset of `flags`: its flags, an integer.
        static let flags = 176

        /// The offset of `projectile`: its projectile's name, 80 bytes of text.
        static let projectile = 180

        /// The offset of `numprojectiles`: the projectiles a shot fires, an integer.
        static let projectileCount = 260

        /// The offset of `hspread`: its horizontal spread, a float.
        static let horizontalSpread = 264

        /// The offset of `vspread`: its vertical spread, a float.
        static let verticalSpread = 268

        /// The offset of `speed`: its projectiles' speed, a float.
        static let speed = 272

        /// The offset of `acceleration`: their acceleration, a float.
        static let acceleration = 276

        /// The offset of `recoil`: its recoil, three floats.
        static let recoil = 280

        /// The offset of `offset`: where it fires from, three floats.
        static let offset = 292

        /// The offset of `angleoffset`: the angle it fires at, three floats.
        static let angleOffset = 304

        /// The offset of `extrazvelocity`: the upward speed it adds, a float.
        static let extraUpwardSpeed = 316

        /// The offset of `ammoamount`: the ammunition a shot uses, an integer.
        static let ammunitionAmount = 320

        /// The offset of `ammoindex`: its ammunition's index, an integer.
        static let ammunitionIndex = 324

        /// The offset of `activate`: the seconds it takes to raise, a float.
        static let activate = 328

        /// The offset of `reload`: the seconds between shots, a float.
        static let reload = 332

        /// The offset of `spinup`: the seconds it takes to spin up, a float.
        static let spinUp = 336

        /// The offset of `spindown`: the seconds it takes to spin down, a float.
        static let spinDown = 340

        /// The offset of `proj`: its projectile, a ``BotMemoryLayout/Projectile``.
        static let projectileInformation = 344
    }

    /// A variable of a chat match, inside `bot_match_t` (`bot_matchvariable_t`, `be_ai_chat.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.MatchVariable.offset)
    /// ```
    enum MatchVariable {
        /// The structure's size in bytes.
        static let size = 8

        /// The offset of `offset`: where it starts in the match's text, a signed byte.
        static let offset = 0

        /// The offset of `length`: how long it is, an integer.
        static let length = 4
    }

    /// A chat match, which `BOTLIB_AI_FIND_MATCH` writes (`bot_match_t`, `be_ai_chat.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.Match.text)
    /// ```
    enum Match {
        /// The structure's size in bytes.
        static let size = 328

        /// The offset of `string`: the text matched, 256 bytes.
        static let text = 0

        /// The offset of `type`: the match's type, an integer.
        static let type = 256

        /// The offset of `subtype`: its subtype, an integer.
        static let subtype = 260

        /// The offset of `variables`: its eight variables, each a ``BotMemoryLayout/MatchVariable``.
        static let variables = 264
    }

    /// A queued chat message, which `BOTLIB_AI_NEXT_CONSOLE_MESSAGE` writes (`bot_consolemessage_t`, `be_ai_chat.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.ConsoleMessage.handle)
    /// ```
    enum ConsoleMessage {
        /// The structure's size in bytes.
        static let size = 276

        /// The offset of `handle`: the message's handle, an integer.
        static let handle = 0

        /// The offset of `time`: when it came, a float.
        static let time = 4

        /// The offset of `type`: its kind, an integer.
        static let type = 8

        /// The offset of `message`: its text, 256 bytes.
        static let message = 12

        /// The offset of `prev`: the library's link to the message before, a 32-bit pointer the game never follows.
        static let previous = 268

        /// The offset of `next`: the library's link to the message after, a 32-bit pointer the game never follows.
        static let next = 272
    }

    /// A script token, which `BOTLIB_PC_READ_TOKEN` writes (`pc_token_t`, `q_shared.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.ScriptToken.type)
    /// ```
    enum ScriptToken {
        /// The structure's size in bytes.
        static let size = 1040

        /// The offset of `type`: the token's type, an integer.
        static let type = 0

        /// The offset of `subtype`: its subtype, an integer.
        static let subtype = 4

        /// The offset of `intvalue`: its value as an integer.
        static let integer = 8

        /// The offset of `floatvalue`: its value as a float.
        static let float = 12

        /// The offset of `string`: its text, 1,024 bytes.
        static let text = 16
    }
}
