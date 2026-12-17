// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: the headers each structure names; offsets from `Reference/botlayouts.py`

extension BotMemoryLayout {
    /// A bot's input, which `BOTLIB_EA_GET_INPUT` writes (`bot_input_t`, `botlib.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.Input.thinkTime)
    /// ```
    enum Input {
        /// The structure's size in bytes.
        static let size = 40

        /// The offset of `thinktime`: the seconds since the bot last thought, a float.
        static let thinkTime = 0

        /// The offset of `dir`: the direction to move in, three floats.
        static let direction = 4

        /// The offset of `speed`: how fast to move, a float.
        static let speed = 16

        /// The offset of `viewangles`: the angles to look along in degrees, three floats.
        static let viewAngles = 20

        /// The offset of `actionflags`: the `ACTION_*` bits, an integer.
        static let actions = 32

        /// The offset of `weapon`: the weapon to hold, an integer.
        static let weapon = 36
    }

    /// A move, which `BOTLIB_USER_COMMAND` reads (`usercmd_t`, `q_shared.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.UserCommand.serverTime)
    /// ```
    enum UserCommand {
        /// The structure's size in bytes.
        static let size = 24

        /// The offset of `serverTime`: the server time the move is for, an integer.
        static let serverTime = 0

        /// The offset of `angles`: the view angles as three 16-bit fractions of a turn, each in an integer.
        static let angles = 4

        /// The offset of `buttons`: the `BUTTON_*` bits, an integer.
        static let buttons = 16

        /// The offset of `weapon`: the weapon, a byte.
        static let weapon = 20

        /// The offset of `forwardmove`: the forward move, a signed byte.
        static let forward = 21

        /// The offset of `rightmove`: the sideways move, a signed byte.
        static let right = 22

        /// The offset of `upmove`: the up move, a signed byte.
        static let up = 23
    }

    /// An entity's state, which `BOTLIB_UPDATENTITY` reads (`bot_entitystate_t`, `botlib.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.EntityState.type)
    /// ```
    enum EntityState {
        /// The structure's size in bytes.
        static let size = 112

        /// The offset of `type`: the entity's type, an integer.
        static let type = 0

        /// The offset of `flags`: the entity's flags, an integer.
        static let flags = 4

        /// The offset of `origin`: where it is, three floats.
        static let origin = 8

        /// The offset of `angles`: its angles, three floats.
        static let angles = 20

        /// The offset of `old_origin`: where it was, three floats.
        static let oldOrigin = 32

        /// The offset of `mins`: its box's lowest corner, three floats.
        static let mins = 44

        /// The offset of `maxs`: its box's highest corner, three floats.
        static let maxs = 56

        /// The offset of `groundent`: the entity it stands on, an integer.
        static let groundEntity = 68

        /// The offset of `solid`: how it is solid, an integer.
        static let solid = 72

        /// The offset of `modelindex`: its model, an integer.
        static let model = 76

        /// The offset of `modelindex2`: its second model, an integer.
        static let secondModel = 80

        /// The offset of `frame`: its model's frame, an integer.
        static let frame = 84

        /// The offset of `event`: its event, an integer.
        static let event = 88

        /// The offset of `eventParm`: the event's parameter, an integer.
        static let eventParameter = 92

        /// The offset of `powerups`: its power-up bits, an integer.
        static let powerUps = 96

        /// The offset of `weapon`: its weapon, an integer.
        static let weapon = 100

        /// The offset of `legsAnim`: its legs' animation, an integer.
        static let legsAnimation = 104

        /// The offset of `torsoAnim`: its torso's animation, an integer.
        static let torsoAnimation = 108
    }

    /// An entity as the library last saw it, which `BOTLIB_AAS_ENTITY_INFO` writes (`aas_entityinfo_t`, `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.EntityInformation.valid)
    /// ```
    enum EntityInformation {
        /// The structure's size in bytes.
        static let size = 140

        /// The offset of `valid`: whether the entity was updated this frame, an integer.
        static let valid = 0

        /// The offset of `type`: the entity's type, an integer.
        static let type = 4

        /// The offset of `flags`: the entity's flags, an integer.
        static let flags = 8

        /// The offset of `ltime`: the library's time of the update, a float.
        static let localTime = 12

        /// The offset of `update_time`: the time between the last two updates, a float.
        static let updateTime = 16

        /// The offset of `number`: the entity's number, an integer.
        static let number = 20

        /// The offset of `origin`: where it is, three floats.
        static let origin = 24

        /// The offset of `angles`: its angles, three floats.
        static let angles = 36

        /// The offset of `old_origin`: where it was, three floats.
        static let oldOrigin = 48

        /// The offset of `lastvisorigin`: where it was last seen, three floats.
        static let lastVisibleOrigin = 60

        /// The offset of `mins`: its box's lowest corner, three floats.
        static let mins = 72

        /// The offset of `maxs`: its box's highest corner, three floats.
        static let maxs = 84

        /// The offset of `groundent`: the entity it stands on, an integer.
        static let groundEntity = 96

        /// The offset of `solid`: how it is solid, an integer.
        static let solid = 100

        /// The offset of `modelindex`: its model, an integer.
        static let model = 104

        /// The offset of `modelindex2`: its second model, an integer.
        static let secondModel = 108

        /// The offset of `frame`: its model's frame, an integer.
        static let frame = 112

        /// The offset of `event`: its event, an integer.
        static let event = 116

        /// The offset of `eventParm`: the event's parameter, an integer.
        static let eventParameter = 120

        /// The offset of `powerups`: its power-up bits, an integer.
        static let powerUps = 124

        /// The offset of `weapon`: its weapon, an integer.
        static let weapon = 128

        /// The offset of `legsAnim`: its legs' animation, an integer.
        static let legsAnimation = 132

        /// The offset of `torsoAnim`: its torso's animation, an integer.
        static let torsoAnimation = 136
    }

    /// An area's description, which `BOTLIB_AAS_AREA_INFO` writes (`aas_areainfo_t`, `be_aas.h`).
    ///
    /// Each constant is a byte offset from the structure's start in the module's memory.
    ///
    /// ```swift
    /// let field = address.advanced(by: BotMemoryLayout.AreaInformation.contents)
    /// ```
    enum AreaInformation {
        /// The structure's size in bytes.
        static let size = 52

        /// The offset of `contents`: the area's contents, an integer.
        static let contents = 0

        /// The offset of `flags`: the area's flags, an integer.
        static let flags = 4

        /// The offset of `presencetype`: the ways of standing that fit, an integer.
        static let presenceType = 8

        /// The offset of `cluster`: the area's cluster, an integer.
        static let cluster = 12

        /// The offset of `mins`: the area's lowest corner, three floats.
        static let mins = 16

        /// The offset of `maxs`: the area's highest corner, three floats.
        static let maxs = 28

        /// The offset of `center`: the area's centre, three floats.
        static let center = 40
    }
}
