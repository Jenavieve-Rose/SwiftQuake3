// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The keys the menu items take themselves (the `*_Key` functions of `ui_qmenu.c`).
extension NativeUserInterface {
    /// Gives a key to the item with the cursor if its type takes keys, running its callback when it changes
    /// (the widget switch of `Menu_DefaultKey`).
    ///
    /// - Parameters:
    ///   - menu: The menu.
    ///   - index: The item's place.
    ///   - key: The key; a field turns enter into tab.
    /// - Returns: The sound to play, or 0 when the item didn't use the key.
    /// - Throws: `EngineError` when a callback stops the level.
    mutating func widgetKey(menu: MenuIdentifier, index: Int, key: inout Int32) throws(EngineError) -> Int32 {
        guard var target = item(menu, index) else { return 0 }
        let sound: Int32
        var event = MenuEvent.activated
        switch target.type {
        case .spinControl: sound = spinControlKey(&target, key: key)
        case .radioButton: sound = radioButtonKey(&target, key: key)
        case .slider: sound = sliderKey(&target, key: key)
        case .scrollList:
            let result = scrollListKey(&target, key: key)
            sound = result.sound
            event = .gotFocus
            store(target, in: menu, at: index)
            if result.tellsCallback, let callback = target.callback {
                try runCallback(callback, menu: menu, item: index, event: event)
            }
            return sound
        case .field:
            sound = fieldKey(&target, key: &key)
            store(target, in: menu, at: index)
            return sound
        default:
            return 0
        }
        store(target, in: menu, at: index)
        if sound != 0, let callback = target.callback {
            try runCallback(callback, menu: menu, item: index, event: event)
        }
        return sound
    }

    /// Switches a radio button on a click over it, a joystick button, enter or an arrow (`RadioButton_Key`).
    ///
    /// - Parameters:
    ///   - item: The radio button.
    ///   - key: The key.
    /// - Returns: The move sound if it switched; otherwise, 0.
    private func radioButtonKey(_ item: inout MenuItem, key: Int32) -> Int32 {
        if key == KeyNumber.mouse1, !item.flags.contains(.hasMouseFocus) { return 0 }
        let switches: [Int32] = [
            KeyNumber.mouse1, KeyNumber.enter, KeyNumber.keypadEnter, KeyNumber.keypadLeftArrow, KeyNumber.leftArrow,
            KeyNumber.keypadRightArrow, KeyNumber.rightArrow,
        ]
        guard switches.contains(key) || KeyNumber.firstJoystickButtons.contains(key) else { return 0 }
        item.value = item.value == 0 ? 1 : 0
        return media.moveSound
    }

    /// Moves a slider to the mouse or a step with the arrows (`Slider_Key`).
    ///
    /// - Parameters:
    ///   - item: The slider.
    ///   - key: The key.
    /// - Returns: The move sound if it moved, the buzz sound at an end, or 0.
    private func sliderKey(_ item: inout MenuItem, key: Int32) -> Int32 {
        var slider = item.slider
        defer { item.slider = slider }
        switch key {
        case KeyNumber.mouse1:
            let x = cursorX - item.x - 2 * Self.smallWidth
            let previous = slider.value
            slider.value =
                (Float(x) / Float(Self.sliderRange * Self.smallWidth)) * (slider.maximum - slider.minimum)
                + slider.minimum
            if slider.value < slider.minimum {
                slider.value = slider.minimum
            } else if slider.value > slider.maximum {
                slider.value = slider.maximum
            }
            return slider.value != previous ? media.moveSound : 0
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow:
            guard slider.value > slider.minimum else { return media.buzzSound }
            slider.value -= 1
            return media.moveSound
        case KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            guard slider.value < slider.maximum else { return media.buzzSound }
            slider.value += 1
            return media.moveSound
        default:
            return 0
        }
    }

    /// Moves a spin control to its next line on a click, or a line either way with the arrows
    /// (`SpinControl_Key`).
    ///
    /// - Parameters:
    ///   - item: The spin control.
    ///   - key: The key.
    /// - Returns: The move sound if it moved, the buzz sound at an end, or 0.
    private func spinControlKey(_ item: inout MenuItem, key: Int32) -> Int32 {
        switch key {
        case KeyNumber.mouse1:
            item.value += 1
            if item.value >= item.list.count { item.value = 0 }
            return media.moveSound
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow:
            guard item.value > 0 else { return media.buzzSound }
            item.value -= 1
            return media.moveSound
        case KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            guard item.value < item.list.count - 1 else { return media.buzzSound }
            item.value += 1
            return media.moveSound
        default:
            return 0
        }
    }
}
