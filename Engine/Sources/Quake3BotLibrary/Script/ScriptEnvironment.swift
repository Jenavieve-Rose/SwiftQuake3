// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/l_script.c (`LoadScriptFile`, `PS_SetBaseFolder`), botlib/l_precomp.c
// (`PC_ExpandBuiltinDefine`'s use of `ctime`)

public import Quake3FileSystem
import Quake3Foundation

/// A type that gives the bot library's script reader the contents of game files (`botimport.FS_FOpenFile`).
///
/// ``GameFileSystem`` is one; tests give text of their own.
public protocol ScriptFileReader: Sendable {
    /// Returns the whole contents of a file, or `nil` if it can't be read.
    ///
    /// - Parameter path: The file's path below the game's folders.
    /// - Returns: The file's bytes.
    func scriptContents(of path: String) -> [UInt8]?
}

extension GameFileSystem: ScriptFileReader {
    /// Returns the whole contents of a file, or `nil` if there is none or its archive is damaged (`FS_FOpenFile`,
    /// which id's reader saw only as a file it couldn't open).
    ///
    /// - Parameter path: The file's path below the game's folders.
    /// - Returns: The file's bytes.
    public func scriptContents(of path: String) -> [UInt8]? { try? contents(of: path) }
}

/// Where the precompiler finds the files it reads and the time it gives `__DATE__` and `__TIME__`.
///
/// id kept the base folder in a global the bot library set before it loaded each kind of file (`PS_SetBaseFolder`)
/// and read the clock with `time`. The port gives each ``Precompiler`` an environment of its own, so the client's
/// menus and the server's bots don't share one.
///
/// ```swift
/// var environment = ScriptEnvironment(files: files)
/// environment.baseFolder = "botfiles"
/// let lexer = environment.loadScript("weapons.c")
/// ```
public struct ScriptEnvironment: Sendable {
    /// The files scripts are read from.
    public var files: any ScriptFileReader

    /// The folder that file names are below (`basefolder`), or empty for the game's own folder.
    public var baseFolder = ""

    /// The clock: the seconds since the start of 1970, in universal time.
    public var clock: @Sendable () -> Int64

    /// Creates an environment that reads from files, with no base folder.
    ///
    /// - Parameters:
    ///   - files: The files.
    ///   - clock: The clock, called where `__DATE__` or `__TIME__` is read; it returns the seconds since the start
    ///     of 1970.
    public init(files: any ScriptFileReader, clock: @escaping @Sendable () -> Int64 = { 0 }) {
        self.files = files
        self.clock = clock
    }

    /// Returns a reader of a file below the base folder, or `nil` if there is no such file (`LoadScriptFile`).
    ///
    /// The path asked for is the base folder, a slash and the name, cut to 63 bytes as id's `MAX_QPATH` buffer cut
    /// it. The script keeps the name without the base folder.
    ///
    /// ```swift
    /// guard let lexer = environment.loadScript("items.c") else { return }
    /// ```
    ///
    /// - Parameter name: The file's name below the base folder.
    /// - Returns: The reader, at the file's start, with its contents compressed.
    public func loadScript(_ name: String) -> ScriptLexer? {
        let path = baseFolder.isEmpty ? name : baseFolder + "/" + name
        guard let contents = files.scriptContents(of: String(gameBytes: path.gameBytes.prefix(63))) else { return nil }
        return ScriptLexer(file: contents, name: name)
    }

    /// The clock's time as `ctime` writes it, in universal time: `Www Mmm dd hh:mm:ss yyyy`.
    ///
    /// id's code read local time; the port reads universal time, so that the same clock gives the same text
    /// everywhere.
    var clockText: String {
        let seconds = clock()
        let days = seconds >= 0 ? seconds / 86_400 : (seconds - 86_399) / 86_400
        let time = seconds - days * 86_400
        let (year, month, day) = Self.civilDate(daysSince1970: days)
        let weekdays = ["Thu", "Fri", "Sat", "Sun", "Mon", "Tue", "Wed"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let weekday = weekdays[Int(((days % 7) + 7) % 7)]
        let twoDigits = { (value: Int64) in value < 10 ? "0\(value)" : "\(value)" }
        let paddedDay = day < 10 ? " \(day)" : "\(day)"
        return "\(weekday) \(months[Int(month - 1)]) \(paddedDay) \(twoDigits(time / 3600)):"
            + "\(twoDigits(time / 60 % 60)):\(twoDigits(time % 60)) \(year)"
    }

    /// Returns the date in the proleptic Gregorian calendar of a day counted from the start of 1970.
    ///
    /// ```swift
    /// ScriptEnvironment.civilDate(daysSince1970: 20_803)  // (2026, 12, 16)
    /// ```
    ///
    /// - Parameter days: The day, 0 for 1 January 1970.
    /// - Returns: The year, the month from 1 and the day of the month from 1.
    static func civilDate(daysSince1970 days: Int64) -> (year: Int64, month: Int64, day: Int64) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}
