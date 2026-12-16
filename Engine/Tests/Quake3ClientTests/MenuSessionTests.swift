// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3FileSystem
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// T13.8: the native `q3_ui` makes the client do what the retail `ui.qvm` does, session by session.
///
/// Each test plays a ``MenuSession`` through a client running the bytecode (`vm_ui 1`) and one running the
/// native port (`vm_ui 0`), with retail data, and compares the render calls, sound calls, console text, key
/// catchers and errors line by line. The bytecode is the oracle (design doc D-5).
@Suite("Native user interface (T13.8)")
struct MenuSessionTests {
    @Test(
        "The framework answers as ui.qvm does (13.7a)", .tags(.retailData), .enabled(if: RetailData.isAvailable),
        arguments: MenuSession.framework)
    func framework(_ session: MenuSession) throws {
        try Self.compare(session)
    }

    @Test(
        "The main, setup and option menus answer as ui.qvm does (13.7b)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable), arguments: MenuSession.mainAndSetup)
    func mainAndSetup(_ session: MenuSession) throws {
        try Self.compare(session)
    }

    @Test(
        "The demo, film and in-game menus answer as ui.qvm does (13.7c)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable), arguments: MenuSession.inGame)
    func inGame(_ session: MenuSession) throws {
        try Self.compare(session)
    }

    @Test(
        "The multiplayer menus and connection screen answer as ui.qvm does (13.7d)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable), arguments: MenuSession.multiplayer)
    func multiplayer(_ session: MenuSession) throws {
        try Self.compare(session)
    }

    @Test(
        "The single-player menus answer as ui.qvm does (13.7e)", .tags(.retailData),
        .enabled(if: RetailData.isAvailable), arguments: MenuSession.singlePlayer)
    func singlePlayer(_ session: MenuSession) throws {
        try Self.compare(session)
    }

    /// Adds mods beside the base game for the mods menu's list and the main menu's TEAM ARENA: Team Arena's
    /// folder and twenty more, each holding an empty archive, most with a description.
    ///
    /// One folder's name is longer than the 15 bytes the menu keeps, one description longer than its 47, and one
    /// mod has no description, so the folder's name stands in.
    ///
    /// - Parameter workspace: The workspace whose `data` folder holds the base game.
    /// - Throws: The file system's error when a file can't be written.
    static func addMods(to workspace: TemporaryWorkspace) throws {
        var mods = [("missionpack", "Quake III Team Arena"), ("averyverylongmodfolder", "Long folder")]
        mods += (1...19).map { number in
            let name = "mod\(number < 10 ? "0" : "")\(number)"
            switch number {
            case 7: return (name, "")
            case 12: return (name, "A description far longer than the mods menu keeps for its list")
            default: return (name, "Mod number \(number)")
            }
        }
        for (folder, description) in mods {
            _ = try workspace.write(Data(), to: "data/\(folder)/zz.pk3")
            if !description.isEmpty {
                _ = try workspace.write(Data(description.utf8), to: "data/\(folder)/description.txt")
            }
        }
    }

    /// Adds 140 demos beside the base game's, more than the demos menu lists, with names short enough that the
    /// file list's buffer holds them all.
    ///
    /// - Parameter workspace: The workspace whose `data` folder holds the base game.
    /// - Throws: The file system's error when a file can't be written.
    static func addDemos(to workspace: TemporaryWorkspace) throws {
        for number in 0..<140 {
            let name = String(number + 1000).dropFirst()
            _ = try workspace.write(Data(), to: "data/baseq3/demos/m\(name).dm_68")
        }
    }

    /// Plays a session through both user interfaces and checks that they made the client do the same.
    ///
    /// The bytecode must have drawn or printed something, so that an empty session can't pass.
    ///
    /// - Parameter session: The session.
    /// - Throws: An error when the retail data can't be mounted.
    static func compare(_ session: MenuSession) throws {
        let workspace = try TemporaryWorkspace()
        let folders = try workspace.linkRetailArchives()
        try addMods(to: workspace)
        try addDemos(to: workspace)
        let bytecode = try MenuSessionReplay(files: try GameFileSystem(folders: folders), isNative: false)
            .play(session)
        let native = try MenuSessionReplay(files: try GameFileSystem(folders: folders), isNative: true).play(session)
        #expect(bytecode.contains { $0.hasPrefix("call\t") || $0.hasPrefix("print\t") })
        let difference = MenuSessionReplay.firstDifference(native, bytecode)
        #expect(difference == nil, "\(difference ?? "")")
    }
}
