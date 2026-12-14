// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation

/// The steps that press keys and edit the console's line.
extension ConsoleReplay {
    /// Runs a step that names, presses or releases keys.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    mutating func runKeyStep(_ step: ReferenceTrace.Step) -> Bool {
        switch step.verb {
        case "keynames":
            for value in UInt8.min...UInt8.max { record(["keyname", KeyCode(rawValue: value).name]) }
        case "keynumber":
            record(["keynumber", KeyCode(named: step.field(0)).map { String($0.rawValue) } ?? "-1"])
        case "keyfor":
            record(["keyfor", bindings.firstKey(boundTo: step.field(0)).map { String($0.rawValue) } ?? "-1"])
        case "hold":
            if let key = KeyCode(named: step.field(0)) { keyStates.setDown(key, step.number(1) != 0) }
        case "key":
            let key = KeyCode(rawValue: UInt8(step.number(0)))
            keyStates.update(key, isDown: step.number(1) != 0)
            runBinding(of: key, isDown: step.number(1) != 0, time: step.number(2))
            record(["keystate", "\(keyStates.repeatCount(of: key)) \(keyStates.heldCount)"])
        case "releaseall":
            for key in keyStates.releaseAll() { runBinding(of: key, isDown: false, time: 0) }
        default: return false
        }
        return true
    }

    /// Runs a step that edits the console's line.
    ///
    /// - Parameter step: The step to try.
    /// - Returns: `true` if the verb belongs here; otherwise, `false`.
    mutating func runFieldStep(_ step: ReferenceTrace.Step) -> Bool {
        let modifiers = keyStates.modifiers
        switch step.verb {
        case "width":
            field.visibleWidth = step.number(0)
            history = CommandHistory(visibleWidth: step.number(0))
        case "clear": field.clear()
        case "clipboard": clipboard = step.field(0)
        case "type":
            for byte in step.field(0).gameBytes { apply(field.type(byte, isOverstriking: isOverstriking)) }
        case "edit":
            if let key = KeyCode(named: step.field(0)) { apply(field.press(key, modifiers: modifiers)) }
        case "enter":
            history.append(field)
            field.clear()
        case "recall":
            if let key = KeyCode(named: step.field(0)), let line = history.recall(key, modifiers: modifiers) {
                field = line
            }
        case "complete":
            let names = commands.names + variables.names
            if let completion = CommandCompletion(of: field.text, names: names) {
                field.replace(with: completion)
                print(completion.listing)
            }
        default: return false
        }
        record(["field", field.text, String(field.cursor), String(field.scroll), isOverstriking ? "1" : "0"])
        return true
    }

    /// Does what an edit asks of the console.
    ///
    /// - Parameter request: The edit's result.
    private mutating func apply(_ request: EditField.Request?) {
        switch request {
        case .paste: field.paste(clipboard, isOverstriking: isOverstriking)
        case .toggleOverstrike: isOverstriking.toggle()
        case nil: break
        }
    }
}
