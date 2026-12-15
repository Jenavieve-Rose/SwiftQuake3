// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation

/// The console's text: the lines printed, with their colours, and how far down the screen it is (`console_t`,
/// `cl_console.c`).
///
/// Every print of the client goes through ``print(_:at:)``, which wraps it into lines of ``lineWidth`` cells. Each
/// cell is a character in its low byte and a colour in the byte above, as in id's `short` cells. The last four lines
/// remember when they were printed, so that the screen can show them over the game for `con_notifytime` seconds.
///
/// ```swift
/// var console = GameConsole()
/// console.print("^1Hello\n", at: client.realTime)
/// ```
public struct GameConsole: Sendable {
    /// The number of cells of text (`CON_TEXTSIZE`).
    public static let capacity = 32768

    /// The number of lines whose print times are kept (`NUM_CON_TIMES`).
    public static let notifyCount = 4

    /// The cells across: the virtual screen's width in small characters, less two (`SCREEN_WIDTH / SMALLCHAR_WIDTH - 2`).
    public static let lineWidth = 78

    /// The number of lines kept.
    public static let lineCount = capacity / lineWidth

    /// An empty cell: a white space.
    static let blank: UInt16 = 7 << 8 | 0x20

    /// The cells, ``lineCount`` lines of ``lineWidth``; the line of a number is that number modulo the count.
    public private(set) var cells = [UInt16](repeating: blank, count: capacity)

    /// The number of the line being printed on.
    public private(set) var current = lineCount - 1

    /// The column of the next character on the current line.
    public private(set) var column = 0

    /// The number of the line at the bottom of the console when it is down.
    public var display = lineCount - 1

    /// When each of the last lines was printed, by line number modulo ``notifyCount``; 0 hides a line.
    public private(set) var times = [Int32](repeating: 0, count: notifyCount)

    /// How far down the screen the console is, 0 to 1.
    public var displayFraction: Float = 0

    /// How far down the screen the console is going.
    public var finalFraction: Float = 0

    /// The height of the console's last drawing, in pixels.
    public var visibleLines: Int32 = 0

    /// The left margin of the text, in pixels.
    public var horizontalAdjust: Float = 0

    /// Creates an empty console.
    public init() {}

    /// Puts text on the console, wrapping it at word boundaries (`CL_ConsolePrint`).
    ///
    /// A colour code changes the colour of the characters after it. A `[skipnotify]` prefix keeps the text off the
    /// screen's notify lines.
    ///
    /// - Parameters:
    ///   - text: The text, one scalar per byte.
    ///   - time: The client's real time, which the notify lines count from.
    public mutating func print(_ text: String, at time: Int32) {
        var bytes = Array(text.gameBytes)
        var skipsNotify = false
        if bytes.starts(with: "[skipnotify]".gameBytes) {
            skipsNotify = true
            bytes.removeFirst(12)
        }
        var colour: UInt16 = 7
        var index = 0
        while index < bytes.count, bytes[index] != 0 {
            let byte = bytes[index]
            if byte == 0x5e, index + 1 < bytes.count, bytes[index + 1] != 0, bytes[index + 1] != 0x5e {
                colour = UInt16((Int(bytes[index + 1]) - 0x30) & 7)
                index += 2
                continue
            }
            // The length of the word, counting signed bytes as id's `char` does.
            var length = 0
            while length < Self.lineWidth {
                let next = index + length < bytes.count ? Int8(bitPattern: bytes[index + length]) : 0
                if next <= 0x20 { break }
                length += 1
            }
            if length != Self.lineWidth, column + length >= Self.lineWidth { feedLine(skipsNotify, at: time) }
            index += 1
            switch byte {
            case 0x0a: feedLine(skipsNotify, at: time)
            case 0x0d: column = 0
            default:
                // id's `char` is signed: a byte above 127 fills the colour bits with ones.
                let cell = byte < 0x80 ? colour << 8 | UInt16(byte) : 0xff00 | UInt16(byte)
                cells[(current % Self.lineCount) * Self.lineWidth + column] = cell
                column += 1
                if column >= Self.lineWidth {
                    feedLine(skipsNotify, at: time)
                    column = 0
                }
            }
        }
        if skipsNotify {
            let previous = current % Self.notifyCount - 1
            times[previous < 0 ? Self.notifyCount - 1 : previous] = 0
        } else {
            times[current % Self.notifyCount] = time
        }
    }

    /// Ends the current line and blanks the next (`Con_Linefeed`).
    ///
    /// - Parameters:
    ///   - skipsNotify: Whether the line stays off the notify lines.
    ///   - time: The client's real time.
    private mutating func feedLine(_ skipsNotify: Bool, at time: Int32) {
        times[current % Self.notifyCount] = skipsNotify ? 0 : time
        column = 0
        if display == current { display += 1 }
        current += 1
        let start = (current % Self.lineCount) * Self.lineWidth
        for index in start..<start + Self.lineWidth { cells[index] = Self.blank }
    }

    /// Returns the cells of the line with `number`.
    ///
    /// - Parameter number: The line's number.
    /// - Returns: The ``lineWidth`` cells.
    public func line(_ number: Int) -> ArraySlice<UInt16> {
        let start = (number % Self.lineCount) * Self.lineWidth
        return cells[start..<start + Self.lineWidth]
    }

    /// Forgets when the last lines were printed, so that none shows over the game (`Con_ClearNotify`).
    public mutating func clearNotify() { times = [Int32](repeating: 0, count: Self.notifyCount) }

    /// Blanks every cell and goes to the bottom (`Con_Clear_f`).
    public mutating func clear() {
        cells = [UInt16](repeating: Self.blank, count: Self.capacity)
        display = current
    }

    /// Moves the view up two lines (`Con_PageUp`).
    public mutating func pageUp() {
        display -= 2
        if current - display >= Self.lineCount { display = current - Self.lineCount + 1 }
    }

    /// Moves the view down two lines (`Con_PageDown`).
    public mutating func pageDown() { display = min(display + 2, current) }

    /// Moves the view to the oldest line (`Con_Top`).
    public mutating func top() {
        display = Self.lineCount
        if current - display >= Self.lineCount { display = current - Self.lineCount + 1 }
    }

    /// Moves the view to the newest line (`Con_Bottom`).
    public mutating func bottom() { display = current }

    /// Moves the console towards where it is going, at `scr_conspeed` screens a second (`Con_RunConsole`).
    ///
    /// - Parameters:
    ///   - isOpen: Whether the console catches keys, which puts it half way down.
    ///   - speed: The value of `scr_conspeed`.
    ///   - frameTime: The frame's milliseconds.
    public mutating func run(isOpen: Bool, speed: Float, frameTime: Int32) {
        finalFraction = isOpen ? 0.5 : 0
        // A float times an int, then a double, as in id's expression.
        let step = Double(speed * Float(frameTime)) * 0.001
        if finalFraction < displayFraction {
            displayFraction = Float(Double(displayFraction) - step)
            if finalFraction > displayFraction { displayFraction = finalFraction }
        } else if finalFraction > displayFraction {
            displayFraction = Float(Double(displayFraction) + step)
            if finalFraction < displayFraction { displayFraction = finalFraction }
        }
    }
}
