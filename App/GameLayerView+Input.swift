// SPDX-License-Identifier: GPL-2.0-or-later
import AppKit
import Quake3Commands
import Quake3Host

extension GameLayerView {
    // MARK: - Keyboard

    /// Sends a key's press and the characters it types.
    ///
    /// - Parameter event: The key event.
    override func keyDown(with event: NSEvent) {
        if let key = MacKeyboard.keyCode(forVirtualKey: event.keyCode) { engine.post(.key(key, isDown: true)) }
        for byte in Self.characters(of: event) { engine.post(.character(byte)) }
    }

    /// Sends a key's release.
    ///
    /// - Parameter event: The key event.
    override func keyUp(with event: NSEvent) {
        if let key = MacKeyboard.keyCode(forVirtualKey: event.keyCode) { engine.post(.key(key, isDown: false)) }
    }

    /// Sends a modifier key's press or release, which AppKit reports as a change of flags.
    ///
    /// - Parameter event: The flags event.
    override func flagsChanged(with event: NSEvent) {
        guard let key = MacKeyboard.keyCode(forVirtualKey: event.keyCode), MacKeyboard.isModifier(key) else { return }
        engine.post(.key(key, isDown: MacKeyboard.isModifierDown(key, flags: event.modifierFlags.rawValue)))
    }

    /// Returns the bytes a key event types, as id's character events had them.
    ///
    /// Delete types a backspace (8), as id's consoles expect; Command-V pastes, as Control-V does (22). Characters
    /// beyond Latin-1, such as the arrow keys' private ones, type nothing.
    ///
    /// - Parameter event: The key event.
    /// - Returns: The characters' bytes.
    static func characters(of event: NSEvent) -> [UInt8] {
        if event.modifierFlags.contains(.command) {
            return event.charactersIgnoringModifiers == "v" ? [22] : []
        }
        return (event.characters ?? "").unicodeScalars.compactMap { scalar in
            if scalar.value == 0x7F { return 8 }
            return scalar.value <= 0xFF ? UInt8(scalar.value) : nil
        }
    }

    // MARK: - Mouse

    /// Sends the left button's press.
    ///
    /// - Parameter event: The mouse event.
    override func mouseDown(with event: NSEvent) { postButton(0, isDown: true) }

    /// Sends the left button's release.
    ///
    /// - Parameter event: The mouse event.
    override func mouseUp(with event: NSEvent) { postButton(0, isDown: false) }

    /// Sends the right button's press.
    ///
    /// - Parameter event: The mouse event.
    override func rightMouseDown(with event: NSEvent) { postButton(1, isDown: true) }

    /// Sends the right button's release.
    ///
    /// - Parameter event: The mouse event.
    override func rightMouseUp(with event: NSEvent) { postButton(1, isDown: false) }

    /// Sends another button's press: the middle button is `MOUSE3`, the next two `MOUSE4` and `MOUSE5`.
    ///
    /// - Parameter event: The mouse event.
    override func otherMouseDown(with event: NSEvent) { postButton(event.buttonNumber, isDown: true) }

    /// Sends another button's release.
    ///
    /// - Parameter event: The mouse event.
    override func otherMouseUp(with event: NSEvent) { postButton(event.buttonNumber, isDown: false) }

    /// Sends the pointer's move, when `GCMouse` doesn't give raw moves.
    ///
    /// - Parameter event: The mouse event.
    override func mouseMoved(with event: NSEvent) {
        if !hasRawMouse { engine.movePointer(horizontal: event.deltaX, vertical: event.deltaY) }
    }

    /// Sends the pointer's move while a button is held, when `GCMouse` doesn't give raw moves.
    ///
    /// - Parameter event: The mouse event.
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    /// Sends the pointer's move while the right button is held, when `GCMouse` doesn't give raw moves.
    ///
    /// - Parameter event: The mouse event.
    override func rightMouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    /// Sends a turn of the wheel as a press and release of `MWHEELUP` or `MWHEELDOWN`, as id's ports did.
    ///
    /// - Parameter event: The scroll event.
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        let key: KeyCode = event.scrollingDeltaY > 0 ? .mouseWheelUp : .mouseWheelDown
        engine.post(.key(key, isDown: true))
        engine.post(.key(key, isDown: false))
    }

    /// Sends a mouse button's press or release.
    ///
    /// - Parameters:
    ///   - index: AppKit's button number: 0 left, 1 right, 2 middle, then the others.
    ///   - isDown: Whether the button went down.
    private func postButton(_ index: Int, isDown: Bool) {
        guard let key = KeyCode.mouse(index + 1) else { return }
        engine.post(.key(key, isDown: isDown))
    }
}
