// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3VM

extension GameClient {
    /// The flag a typed character carries to the user interface (`K_CHAR_FLAG`, `keycodes.h`).
    static let characterFlag: Int32 = 1024

    /// The event of no event for `cgame`, which `CG_EVENT_HANDLING` turns the cgame's catching off with
    /// (`CGAME_EVENT_NONE`, `cg_public.h`).
    static let noClientGameEvent: Int32 = 0

    /// Handles a key going down or up: the console, the menus, chat, the cgame or the key's binding gets it
    /// (`CL_KeyEvent`, `cl_keys.c`).
    ///
    /// ```swift
    /// try client.keyEvent(.mouse1, isDown: true, time: 1000)
    /// ```
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: `true` for a press or a repeat; `false` for a release.
    ///   - time: The event's time in milliseconds, which a button's command carries.
    /// - Throws: `EngineError` when a module or a command fails.
    public func keyEvent(_ key: KeyCode, isDown: Bool, time: UInt32) throws(EngineError) {
        try keyEvent(key, isDown: isDown, time: time, calling: callModule)
    }

    /// Handles a key going down or up, calling the modules through `call`.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - isDown: `true` for a press or a repeat; `false` for a release.
    ///   - time: The event's time in milliseconds.
    ///   - call: Calls a module: the client's own machines, or one that is running a system call.
    /// - Throws: `EngineError` when a module or a command fails.
    func keyEvent(_ key: KeyCode, isDown: Bool, time: UInt32, calling call: ModuleCaller) throws(EngineError) {
        keys.update(key, isDown: isDown)
        if key == KeyCode("`") || key == KeyCode("~") {
            if isDown { toggleConsole() }
            return
        }
        var key = key
        if isDown, key.rawValue < 128 || key == .mouse1, connection.isPlayingDemo || state == .cinematic,
            keyCatchers.isEmpty, variables.number("com_cameraMode") == 0
        {
            try setVariable("nextdemo", to: "")
            key = .escape
        }
        let number = Int32(key.rawValue)
        if key == .escape, isDown {
            if keyCatchers.contains(.message) { return try messageKey(key) }
            if keyCatchers.contains(.game) {
                keyCatchers.remove(.game)
                _ = try call(.clientGame, ClientGameExport.eventHandling.rawValue, [Self.noClientGameEvent])
                return
            }
            guard keyCatchers.contains(.userInterface) else {
                if state == .active, !connection.isPlayingDemo {
                    _ = try call(
                        .userInterface, UserInterfaceExport.setActiveMenu.rawValue, [UserInterfaceMenu.inGame.rawValue])
                } else {
                    try disconnectCommand()
                    sound.stopAllSounds()
                    _ = try call(
                        .userInterface, UserInterfaceExport.setActiveMenu.rawValue, [UserInterfaceMenu.main.rawValue])
                }
                return
            }
            _ = try call(.userInterface, UserInterfaceExport.keyEvent.rawValue, [number, 1])
            return
        }
        guard isDown else {
            shell.runBinding(of: key, isDown: false, time: Int(time))
            if keyCatchers.contains(.userInterface) {
                _ = try call(.userInterface, UserInterfaceExport.keyEvent.rawValue, [number, 0])
            } else if keyCatchers.contains(.game) {
                _ = try call(.clientGame, ClientGameExport.keyEvent.rawValue, [number, 0])
            }
            return
        }
        if keyCatchers.contains(.console) {
            try consoleKey(key)
        } else if keyCatchers.contains(.userInterface) {
            _ = try call(.userInterface, UserInterfaceExport.keyEvent.rawValue, [number, 1])
        } else if keyCatchers.contains(.game) {
            _ = try call(.clientGame, ClientGameExport.keyEvent.rawValue, [number, 1])
        } else if keyCatchers.contains(.message) {
            try messageKey(key)
        } else if state == .disconnected {
            try consoleKey(key)
        } else {
            shell.runBinding(of: key, isDown: true, time: Int(time))
        }
    }

    /// Handles a typed character: the console's line, the menus or the chat line gets it (`CL_CharEvent`).
    ///
    /// - Parameter character: The character's byte.
    /// - Throws: `EngineError` when the user interface fails.
    public func characterEvent(_ character: UInt8) throws(EngineError) {
        guard character != UInt8(ascii: "`"), character != UInt8(ascii: "~") else { return }
        if keyCatchers.contains(.console)
            || (!keyCatchers.contains(.userInterface) && !keyCatchers.contains(.message)
                && state == .disconnected)
        {
            applyEdit(consoleField.type(character, isOverstriking: isOverstriking), to: &consoleField)
        } else if keyCatchers.contains(.userInterface) {
            try callUserInterface(.keyEvent, Int32(character) | Self.characterFlag, 1)
        } else if keyCatchers.contains(.message) {
            applyEdit(chatField.type(character, isOverstriking: isOverstriking), to: &chatField)
        }
    }

    /// Does what an edit asks: pastes the clipboard's first line (`Field_Paste`), or toggles overstriking.
    ///
    /// - Parameters:
    ///   - request: The edit's request, if it made one.
    ///   - field: The field that was edited.
    private func applyEdit(_ request: EditField.Request?, to field: inout EditField) {
        switch request {
        case .paste:
            // Sys_GetClipboardData (win_main.c): the first piece between line breaks and backspaces.
            let text = readClipboard().split { "\n\r\u{8}".contains($0) }.first.map(String.init) ?? ""
            field.paste(text, isOverstriking: isOverstriking)
        case .toggleOverstrike: isOverstriking.toggle()
        case nil: break
        }
    }

    /// Lets every key that is down go up, as if released (`Key_ClearStates`).
    ///
    /// - Parameter call: Calls a module: the client's own machines, or one that is running a system call.
    /// - Throws: `EngineError` when a module or a command fails.
    func clearKeyStates(calling call: ModuleCaller) throws(EngineError) {
        for key in keys.releaseAll() {
            try keyEvent(key, isDown: false, time: 0, calling: call)
        }
        keys = KeyStates()
    }

    /// Handles a key on the console: running the line, completing it, recalling history, scrolling or editing
    /// (`Console_Key`).
    ///
    /// - Parameter key: The key, which went down.
    /// - Throws: `EngineError` when drawing the screen fails.
    private func consoleKey(_ key: KeyCode) throws(EngineError) {
        let modifiers = keys.modifiers
        let isControl = keys.isDown(.control)
        if key == KeyCode("l"), isControl { return shell.addCommandText("clear\n") }
        if key == .enter || key == .keypadEnter {
            var text = consoleField.text
            if state != .active, !text.hasPrefix("\\"), !text.hasPrefix("/") {
                text = "\\" + text
                consoleField.clear()
                consoleField.paste(text, isOverstriking: false)
            }
            print("]\(text)\n")
            if text.hasPrefix("\\") || text.hasPrefix("/") {
                shell.addCommandText(String(text.dropFirst()) + "\n")
            } else if text.isEmpty {
                return
            } else {
                shell.addCommandText("cmd say \(text)\n")
            }
            history.append(consoleField)
            consoleField.clear()
            if state == .disconnected { try updateScreen() }
            return
        }
        if key == .tab {
            let names = commands.names + variables.names
            if let completion = CommandCompletion(of: consoleField.text, names: names) {
                consoleField.replace(with: completion)
                print(completion.listing)
            }
            return
        }
        if let line = history.recall(key, modifiers: modifiers) {
            consoleField = line
            return
        }
        switch key {
        case .pageUp: console.pageUp()
        case .pageDown: console.pageDown()
        case .mouseWheelUp:
            for _ in 0..<(isControl ? 3 : 1) { console.pageUp() }
        case .mouseWheelDown:
            for _ in 0..<(isControl ? 3 : 1) { console.pageDown() }
        case .home where isControl: console.top()
        case .end where isControl: console.bottom()
        default: applyEdit(consoleField.press(key, modifiers: modifiers), to: &consoleField)
        }
    }

    /// Handles a key on the chat line: sending it, closing it or editing it (`Message_Key`).
    ///
    /// - Parameter key: The key, which went down.
    /// - Throws: `EngineError` when the reliable commands overflow.
    private func messageKey(_ key: KeyCode) throws(EngineError) {
        if key == .escape {
            keyCatchers.remove(.message)
            chatField.clear()
            return
        }
        if key == .enter || key == .keypadEnter {
            let text = chatField.text
            if !text.isEmpty, state == .active {
                if chatPlayer != -1 {
                    try addReliableCommand("tell \(chatPlayer) \"\(text)\"\n")
                } else if isTeamChat {
                    try addReliableCommand("say_team \"\(text)\"\n")
                } else {
                    try addReliableCommand("say \"\(text)\"\n")
                }
            }
            keyCatchers.remove(.message)
            chatField.clear()
            return
        }
        applyEdit(chatField.press(key, modifiers: keys.modifiers), to: &chatField)
    }
}
