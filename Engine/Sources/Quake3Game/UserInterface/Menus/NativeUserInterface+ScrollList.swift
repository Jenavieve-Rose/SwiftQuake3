// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The keys of a scroll list (`ScrollList_Key`, `ui_qmenu.c`).
extension NativeUserInterface {
    /// Moves a scroll list's chosen line for a click, home, end, the page keys, the arrows or a letter
    /// (`ScrollList_Key`).
    ///
    /// Where id calls the list's callback with `QM_GOTFOCUS`, this returns `tellsCallback` so the caller calls
    /// it once the list is stored. A letter picks the next line starting with it, as a Windows list box does.
    ///
    /// - Parameters:
    ///   - item: The scroll list.
    ///   - key: The key.
    /// - Returns: The sound to play (0 when the list didn't use the key) and whether the callback is told.
    func scrollListKey(_ item: inout MenuItem, key: Int32) -> (sound: Int32, tellsCallback: Bool) {
        let hasCallback = item.callback != nil
        var list = item.list
        defer { item.list = list }
        func choose(_ line: Int32) -> Bool {
            list.oldValue = item.value
            item.value = line
            return list.oldValue != item.value && hasCallback
        }
        switch key {
        case KeyNumber.mouse1:
            guard item.flags.contains(.hasMouseFocus) else { break }
            var x = item.x
            let width = Self.scrollListWidth(list)
            if item.flags.contains(.centreJustify) { x -= width / 2 }
            if isCursorIn(x: x, y: item.y, width: width, height: list.height * Self.smallHeight) {
                let column = ((cursorX - x) / Self.smallWidth) / (list.width + list.separation)
                let index = column * list.height + (cursorY - item.y) / Self.smallHeight
                if list.top + index < list.count, choose(list.top + index) {
                    return (media.moveSound, true)
                }
            }
            return (media.nullSound, false)
        case KeyNumber.keypadHome, KeyNumber.home:
            list.top = 0
            return choose(0) ? (media.moveSound, true) : (media.buzzSound, false)
        case KeyNumber.keypadEnd, KeyNumber.end:
            let last = list.count - 1
            list.oldValue = item.value
            item.value = last
            if list.columns > 1 {
                list.top = (last / list.height + 1) * list.height - list.columns * list.height
            } else {
                list.top = last - (list.height - 1)
            }
            if list.top < 0 { list.top = 0 }
            return list.oldValue != item.value && hasCallback ? (media.moveSound, true) : (media.buzzSound, false)
        case KeyNumber.pageUp, KeyNumber.keypadPageUp:
            if list.columns > 1 { return (media.nullSound, false) }
            guard item.value > 0 else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value = max(item.value - (list.height - 1), 0)
            list.top = max(item.value, 0)
            return (media.moveSound, hasCallback)
        case KeyNumber.pageDown, KeyNumber.keypadPageDown:
            if list.columns > 1 { return (media.nullSound, false) }
            guard item.value < list.count - 1 else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value = min(item.value + (list.height - 1), list.count - 1)
            list.top = max(item.value - (list.height - 1), 0)
            return (media.moveSound, hasCallback)
        case KeyNumber.keypadUpArrow, KeyNumber.upArrow:
            guard item.value != 0 else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value -= 1
            if item.value < list.top {
                list.top -= list.columns == 1 ? 1 : list.height
            }
            return (media.moveSound, hasCallback)
        case KeyNumber.keypadDownArrow, KeyNumber.downArrow:
            guard item.value != list.count - 1 else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value += 1
            if item.value >= list.top + list.columns * list.height {
                list.top += list.columns == 1 ? 1 : list.height
            }
            return (media.moveSound, hasCallback)
        case KeyNumber.keypadLeftArrow, KeyNumber.leftArrow:
            if list.columns == 1 { return (media.nullSound, false) }
            guard item.value >= list.height else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value -= list.height
            if item.value < list.top { list.top -= list.height }
            return (media.moveSound, hasCallback)
        case KeyNumber.keypadRightArrow, KeyNumber.rightArrow:
            if list.columns == 1 { return (media.nullSound, false) }
            let next = item.value + list.height
            guard next < list.count else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value = next
            if item.value > list.top + list.columns * list.height - 1 { list.top += list.height }
            return (media.moveSound, hasCallback)
        default:
            break
        }
        if key == KeyNumber.mouse1 { return (0, false) }
        return findLine(startingWith: key, in: &item, list: &list, hasCallback: hasCallback)
    }

    /// Chooses the next line after the chosen one that starts with a letter, scrolling to show it (the end of
    /// `ScrollList_Key`).
    ///
    /// - Parameters:
    ///   - key: The key; only printable characters pick lines.
    ///   - item: The scroll list, whose chosen line changes.
    ///   - list: The list's lines and scroll.
    ///   - hasCallback: Whether the list has a callback to tell.
    /// - Returns: 0 for a key that is not printable, the move sound if the line changed, else the buzz sound;
    ///   and whether the callback is told.
    private func findLine(
        startingWith key: Int32, in item: inout MenuItem, list: inout MenuList, hasCallback: Bool
    ) -> (sound: Int32, tellsCallback: Bool) {
        guard (0x20...0x7E).contains(key) else { return (0, false) }
        let letter = KeyNumber.lowercased(key)
        var offset: Int32 = 1
        while offset <= list.count {
            let line = (item.value + offset) % list.count
            offset += 1
            let first = list.names.indices.contains(Int(line)) ? list.names[Int(line)].gameBytes.first : nil
            let character = KeyNumber.lowercased(first.map { Int32(Int8(bitPattern: $0)) } ?? 0)
            guard character == letter else { continue }
            if line < list.top {
                list.top = line
            } else if line > list.top + list.height - 1 {
                list.top = line + 1 - list.height
            }
            guard item.value != line else { return (media.buzzSound, false) }
            list.oldValue = item.value
            item.value = line
            return (media.moveSound, hasCallback)
        }
        return (media.buzzSound, false)
    }
}
