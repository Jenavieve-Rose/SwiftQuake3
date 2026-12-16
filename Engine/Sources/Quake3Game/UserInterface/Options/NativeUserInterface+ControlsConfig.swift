// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

extension NativeUserInterface {
    /// Finds each command's first two keys and sets the switches and sliders from their variables
    /// (`Controls_GetConfig` and `Controls_GetKeyAssignment`, `ui_controls2.c`).
    mutating func readControls() {
        let bindings = (0..<Int32(256)).map { key in
            String(gameBytes: Array(services.keyBinding(key).gameBytes.prefix(255)))
        }
        for (number, binding) in ControlBinding.all.enumerated() {
            let keys = bindings.indices.filter {
                !bindings[$0].isEmpty && bindings[$0].matchesIgnoringCase(binding.command)
            }
            controls.keys[number] = (keys.first.map(Int32.init) ?? -1, keys.dropFirst().first.map(Int32.init) ?? -1)
        }
        func clamped(_ name: String, _ minimum: Float, _ maximum: Float) -> Float {
            min(max(services.variableValue(name), minimum), maximum)
        }
        setControl(.invertMouse, services.variableValue("m_pitch") < 0 ? 1 : 0)
        setControl(.smoothMouse, clamped("m_filter", 0, 1))
        setControl(.alwaysRun, clamped("cl_run", 0, 1))
        setControl(.autoSwitch, clamped("cg_autoswitch", 0, 1))
        setControl(.mouseSpeed, clamped("sensitivity", 2, 30))
        setControl(.joystick, clamped("in_joystick", 0, 1))
        setControl(.joystickThreshold, clamped("joy_threshold", 0.05, 0.75))
        setControl(.freeLook, clamped("cl_freelook", 0, 1))
    }

    /// Sets a switch, cutting the value to a whole number, or a slider.
    ///
    /// - Parameters:
    ///   - setting: The widget.
    ///   - value: Its value.
    private mutating func setControl(_ setting: ControlSetting, _ value: Float) {
        guard let index = controlIndex(setting.rawValue) else { return }
        if setting == .mouseSpeed || setting == .joystickThreshold {
            menus[.controls]?.items[index].slider.value = value
        } else {
            menus[.controls]?.items[index].value = Int32(truncating: value)
        }
    }

    /// A switch's value, or a slider's.
    ///
    /// - Parameter setting: The widget.
    /// - Returns: Its value.
    private func control(_ setting: ControlSetting) -> Float {
        guard let index = controlIndex(setting.rawValue), let item = item(.controls, index) else { return 0 }
        return item.type == .slider ? item.slider.value : Float(item.value)
    }

    /// Binds each command's keys and stores the switches and sliders, then restarts the input
    /// (`Controls_SetConfig`).
    ///
    /// - Throws: `EngineError` when a variable can't be set.
    func saveControls() throws(EngineError) {
        for (number, binding) in ControlBinding.all.enumerated() {
            let (first, second) = controls.keys[number]
            guard first != -1 else { continue }
            services.setKeyBinding(first, to: binding.command)
            if second != -1 { services.setKeyBinding(second, to: binding.command) }
        }
        let pitch = abs(services.variableValue("m_pitch"))
        try services.setVariableValue("m_pitch", to: control(.invertMouse) != 0 ? -pitch : pitch)
        try services.setVariableValue("m_filter", to: control(.smoothMouse))
        try services.setVariableValue("cl_run", to: control(.alwaysRun))
        try services.setVariableValue("cg_autoswitch", to: control(.autoSwitch))
        try services.setVariableValue("sensitivity", to: control(.mouseSpeed))
        try services.setVariableValue("in_joystick", to: control(.joystick))
        try services.setVariableValue("joy_threshold", to: control(.joystickThreshold))
        try services.setVariableValue("cl_freelook", to: control(.freeLook))
        try services.executeText("in_restart\n", timing: .append)
    }

    /// Poses the model for a command: standing with no weapon change, turned a little to the left, unless the
    /// command moves, turns, aims, arms, fires, gestures or chats (`Controls_UpdateModel`).
    ///
    /// - Parameter animation: The command's animation.
    mutating func updateControlsModel(_ animation: ControlAnimation) {
        var view = Vector3(0, 180 - 30, 0)
        var move = Vector3(0, 180 - 30, 0)
        var legs = Animation.legsIdle.rawValue
        var torso = Animation.torsoStand.rawValue
        var weapon: Int32 = -1
        var isChatting = false
        let weapons: [Weapon] = [
            .gauntlet, .machineGun, .shotgun, .grenadeLauncher, .rocketLauncher, .lightningGun, .railgun, .plasmaGun,
            .bfg, .grapplingHook,
        ]
        switch animation {
        case .run: legs = Animation.legsRun.rawValue
        case .walk: legs = Animation.legsWalk.rawValue
        case .back: legs = Animation.legsBack.rawValue
        case .jump: legs = Animation.legsJump.rawValue
        case .crouch: legs = Animation.legsIdleCrouched.rawValue
        case .turnLeft: view.y += 90
        case .turnRight: view.y -= 90
        case .stepLeft:
            legs = Animation.legsWalk.rawValue
            move.y = view.y + 90
        case .stepRight:
            legs = Animation.legsWalk.rawValue
            move.y = view.y - 90
        case .lookUp: view.x = -45
        case .lookDown: view.x = 45
        case .weapon(let number):
            if (1...10).contains(number) { weapon = weapons[Int(number) - 1].rawValue }
        case .attack: torso = Animation.torsoAttack.rawValue
        case .gesture: torso = Animation.torsoGesture.rawValue
        case .die:
            legs = Animation.death1.rawValue
            torso = Animation.death1.rawValue
            weapon = Weapon.none.rawValue
        case .chat: isChatting = true
        case .idle: break
        }
        var player = controls.player
        setPlayerInformation(
            &player, legsAnimation: legs, torsoAnimation: torso, viewAngles: view, moveAngles: move, weapon: weapon,
            isChatting: isChatting)
        controls.player = player
    }

    /// Draws the model, reloading it when the `model` variable has changed (`Controls_DrawPlayer`).
    ///
    /// - Parameter item: The model's item.
    /// - Throws: `EngineError` when the model can't be loaded or drawn.
    mutating func drawControlsPlayer(_ item: MenuItem) throws(EngineError) {
        let model = String(gameBytes: Array(services.variableText("model").gameBytes.prefix(63)))
        if model != controls.modelName {
            var player = controls.player
            try setPlayerModel(&player, to: model)
            controls.player = player
            controls.modelName = model
            updateControlsModel(.idle)
        }
        var player = controls.player
        try drawPlayer(
            x: Float(item.x), y: Float(item.y), width: Float(item.bitmap.width), height: Float(item.bitmap.height),
            player: &player, time: realTime / 2)
        controls.player = player
    }
}
