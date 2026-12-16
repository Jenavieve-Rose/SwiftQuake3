// SPDX-License-Identifier: GPL-2.0-or-later

/// What the controls menu's model does while a binding has the cursor (`ANIM_IDLE` to `ANIM_CHAT`,
/// `ui_controls2.c`).
enum ControlAnimation {
    /// Standing (`ANIM_IDLE`).
    case idle

    /// Running (`ANIM_RUN`).
    case run

    /// Walking (`ANIM_WALK`).
    case walk

    /// Walking backwards (`ANIM_BACK`).
    case back

    /// Jumping (`ANIM_JUMP`).
    case jump

    /// Crouching (`ANIM_CROUCH`).
    case crouch

    /// Stepping left (`ANIM_STEPLEFT`).
    case stepLeft

    /// Stepping right (`ANIM_STEPRIGHT`).
    case stepRight

    /// Turned to the left (`ANIM_TURNLEFT`).
    case turnLeft

    /// Turned to the right (`ANIM_TURNRIGHT`).
    case turnRight

    /// Looking up (`ANIM_LOOKUP`).
    case lookUp

    /// Looking down (`ANIM_LOOKDOWN`).
    case lookDown

    /// Holding a weapon, from 1, the gauntlet, to 10, the grappling hook (`ANIM_WEAPON1` to `ANIM_WEAPON10`).
    case weapon(Int32)

    /// Firing (`ANIM_ATTACK`).
    case attack

    /// Gesturing (`ANIM_GESTURE`).
    case gesture

    /// Dying (`ANIM_DIE`).
    case die

    /// Chatting (`ANIM_CHAT`).
    case chat
}

/// A command the controls menu binds keys to (`bind_t`, `ui_controls2.c`).
///
/// Its number is its place in ``all``, which is also its item's `id`.
///
/// ```swift
/// let forward = ControlBinding.all[3]  // "+forward", "walk forward"
/// ```
struct ControlBinding {
    /// The console command a key runs (`command`).
    let command: String

    /// The label in the menu (`label`).
    let label: String

    /// What the model does while it has the cursor (`anim`).
    let animation: ControlAnimation

    /// The commands, in id's order (`g_bindings`).
    ///
    /// id's table also holds a default key for each, which only its unreachable defaults button reads.
    static let all: [ControlBinding] = [
        ControlBinding(command: "+scores", label: "show scores", animation: .idle),
        ControlBinding(command: "+button2", label: "use item", animation: .idle),
        ControlBinding(command: "+speed", label: "run / walk", animation: .run),
        ControlBinding(command: "+forward", label: "walk forward", animation: .walk),
        ControlBinding(command: "+back", label: "backpedal", animation: .back),
        ControlBinding(command: "+moveleft", label: "step left", animation: .stepLeft),
        ControlBinding(command: "+moveright", label: "step right", animation: .stepRight),
        ControlBinding(command: "+moveup", label: "up / jump", animation: .jump),
        ControlBinding(command: "+movedown", label: "down / crouch", animation: .crouch),
        ControlBinding(command: "+left", label: "turn left", animation: .turnLeft),
        ControlBinding(command: "+right", label: "turn right", animation: .turnRight),
        ControlBinding(command: "+strafe", label: "sidestep / turn", animation: .idle),
        ControlBinding(command: "+lookup", label: "look up", animation: .lookUp),
        ControlBinding(command: "+lookdown", label: "look down", animation: .lookDown),
        ControlBinding(command: "+mlook", label: "mouse look", animation: .idle),
        ControlBinding(command: "centerview", label: "center view", animation: .idle),
        ControlBinding(command: "+zoom", label: "zoom view", animation: .idle),
        ControlBinding(command: "weapon 1", label: "gauntlet", animation: .weapon(1)),
        ControlBinding(command: "weapon 2", label: "machinegun", animation: .weapon(2)),
        ControlBinding(command: "weapon 3", label: "shotgun", animation: .weapon(3)),
        ControlBinding(command: "weapon 4", label: "grenade launcher", animation: .weapon(4)),
        ControlBinding(command: "weapon 5", label: "rocket launcher", animation: .weapon(5)),
        ControlBinding(command: "weapon 6", label: "lightning", animation: .weapon(6)),
        ControlBinding(command: "weapon 7", label: "railgun", animation: .weapon(7)),
        ControlBinding(command: "weapon 8", label: "plasma gun", animation: .weapon(8)),
        ControlBinding(command: "weapon 9", label: "BFG", animation: .weapon(9)),
        ControlBinding(command: "+attack", label: "attack", animation: .attack),
        ControlBinding(command: "weapprev", label: "prev weapon", animation: .idle),
        ControlBinding(command: "weapnext", label: "next weapon", animation: .idle),
        ControlBinding(command: "+button3", label: "gesture", animation: .gesture),
        ControlBinding(command: "messagemode", label: "chat", animation: .chat),
        ControlBinding(command: "messagemode2", label: "chat - team", animation: .chat),
        ControlBinding(command: "messagemode3", label: "chat - target", animation: .chat),
        ControlBinding(command: "messagemode4", label: "chat - attacker", animation: .chat),
    ]
}

/// The controls menu's widgets that set variables rather than bind keys, as their `id`s (`ID_FREELOOK` to
/// `ID_SMOOTHMOUSE`, `ui_controls2.c`).
enum ControlSetting: Int32 {
    /// Free look (`ID_FREELOOK`).
    case freeLook = 34

    /// An inverted mouse (`ID_INVERTMOUSE`).
    case invertMouse = 35

    /// Always running (`ID_ALWAYSRUN`).
    case alwaysRun = 36

    /// Switching to a better weapon on pickup (`ID_AUTOSWITCH`).
    case autoSwitch = 37

    /// The mouse speed slider (`ID_MOUSESPEED`).
    case mouseSpeed = 38

    /// The joystick (`ID_JOYENABLE`).
    case joystick = 39

    /// The joystick threshold slider (`ID_JOYTHRESHOLD`).
    case joystickThreshold = 40

    /// A smoothed mouse (`ID_SMOOTHMOUSE`).
    case smoothMouse = 41

    /// The widget's label.
    var label: String {
        switch self {
        case .freeLook: "free look"
        case .invertMouse: "invert mouse"
        case .alwaysRun: "always run"
        case .autoSwitch: "autoswitch weapons"
        case .mouseSpeed: "mouse speed"
        case .joystick: "joystick"
        case .joystickThreshold: "joystick threshold"
        case .smoothMouse: "smooth mouse"
        }
    }
}

/// The controls menu's state (`s_controls` and the bindings of `g_bindings`, `ui_controls2.c`).
///
/// ```swift
/// controls = ControlsState()
/// ```
struct ControlsState {
    /// The first and second key of each command, -1 for none, in the order of ``ControlBinding/all`` (`bind1`,
    /// `bind2`).
    var keys: [(Int32, Int32)] = Array(repeating: (-1, -1), count: ControlBinding.all.count)

    /// The group showing: 0 move, 1 look, 2 shoot, 3 misc (`section`).
    var section = 1

    /// A Boolean value that indicates whether the next key is bound to the command at the cursor
    /// (`waitingforkey`).
    var isWaitingForKey = false

    /// A Boolean value that indicates whether anything has changed, to store on leaving (`changesmade`).
    var hasChanges = false

    /// The model shown, as drawn (`playerinfo`).
    var player = PlayerModel()

    /// The `model` variable the model was last loaded for; empty when the menu opens (`playerModel`).
    var modelName = ""
}
