// SPDX-License-Identifier: GPL-2.0-or-later
public import Foundation
public import Quake3Commands
public import Quake3Foundation

/// Where the game's files are and which game is running, the settings ``GameFileSystem`` starts from.
///
/// The host makes one from the console's variables with ``init(registeringIn:data:saved:)``, and tests make
/// one directly. ``data`` and ``disc`` hold the player's own copy of the game and are only ever read;
/// everything the game writes goes to ``saved``.
///
/// ```swift
/// let folders = GameFolders(data: installation, saved: GameFolders.defaultSavedFolder, game: "missionpack")
/// let files = try GameFileSystem(folders: folders)
/// ```
public struct GameFolders: Equatable, Sendable {
    /// The folder for everything the game writes when the player names no other.
    ///
    /// It is `SwiftQuake3` in the user's `Application Support` folder.
    public static let defaultSavedFolder = URL.applicationSupportDirectory.appending(
        path: "SwiftQuake3", directoryHint: .isDirectory)

    /// The folder that holds `baseq3` and the other game folders (`fs_basepath`).
    public var data: URL

    /// The folder for saved files, which is also searched, and before the others (`fs_homepath`).
    public var saved: URL

    /// A folder searched after the others, or `nil` for none (`fs_cdpath`).
    public var disc: URL?

    /// The folder of another mod that the running one builds on, or empty (`fs_basegame`).
    public var parentGame: String

    /// The folder of the running mod or mission pack, or empty for the base game (`fs_game`).
    public var game: String

    /// Creates the settings.
    ///
    /// - Parameters:
    ///   - data: The folder that holds `baseq3`.
    ///   - saved: The folder for saved files.
    ///   - disc: A folder searched after the others.
    ///   - parentGame: The folder of a mod that `game` builds on. Empty means none.
    ///   - game: The folder of the running mod. Empty means the base game.
    public init(data: URL, saved: URL, disc: URL? = nil, parentGame: String = "", game: String = "") {
        self.data = data
        self.saved = saved
        self.disc = disc
        self.parentGame = parentGame
        self.game = game
    }

    /// Creates the settings from the console's variables, which are registered first (`FS_Startup`, `files.c`).
    ///
    /// Set the variables the player gave on the command line before this.
    ///
    /// ```swift
    /// let folders = try GameFolders(
    ///     registeringIn: &variables, data: chosenFolder, saved: GameFolders.defaultSavedFolder)
    /// ```
    ///
    /// - Parameters:
    ///   - variables: The console's variables.
    ///   - data: The default of `fs_basepath`.
    ///   - saved: The default of `fs_homepath`.
    /// - Throws: `EngineError` when there are too many variables.
    public init(
        registeringIn variables: inout ConsoleVariables, data: URL, saved: URL
    ) throws(EngineError) {
        try variables.register("fs_cdpath", defaultValue: "", flags: .initialisation)
        try variables.register("fs_basepath", defaultValue: data.consolePath, flags: .initialisation)
        try variables.register("fs_basegame", defaultValue: "", flags: .initialisation)
        try variables.register("fs_homepath", defaultValue: saved.consolePath, flags: .initialisation)
        try variables.register("fs_game", defaultValue: "", flags: [.initialisation, .systemInfo])
        let disc = variables.string("fs_cdpath")
        self.init(
            data: Self.folder(at: variables.string("fs_basepath")),
            saved: Self.folder(at: variables.string("fs_homepath")),
            disc: disc.isEmpty ? nil : Self.folder(at: disc),
            parentGame: variables.string("fs_basegame"), game: variables.string("fs_game"))
    }

    /// Returns the location a path variable names.
    ///
    /// - Parameter path: The variable's value.
    /// - Returns: The folder's location.
    private static func folder(at path: String) -> URL {
        URL(filePath: path.diskText, directoryHint: .isDirectory)
    }

    /// The folders to search, the last one first.
    var roots: [URL] { [disc, data, saved].compactMap(\.self) }

    /// The game folders to search in each root, the last one first.
    var games: [String] {
        let added = [parentGame, game].filter { !$0.isEmpty && !$0.matchesIgnoringCase(BaseGame.directoryName) }
        return [BaseGame.directoryName] + added
    }

    /// Checks that the settings can't lead outside the folders, or to writing among the player's data.
    ///
    /// A server can set `fs_game`, so its value is not trusted.
    ///
    /// - Throws: `EngineError.drop(_:)` when a game isn't the name of a folder, and `EngineError.fatal(_:)` when
    ///   the folder for saved files and one of the others are the same or one holds the other.
    func validate() throws(EngineError) {
        for name in games where !Self.isFolderName(name) { throw .drop("Invalid game folder \"\(name)\"") }
        for folder in [data, disc].compactMap(\.self) where saved.isWithin(folder) || folder.isWithin(saved) {
            throw .fatal(
                "\(saved.consolePath) can't hold saved files: it must be apart from the game's data in "
                    + "\(folder.consolePath), which is never written to")
        }
    }

    /// Returns `true` if text names a folder directly inside another; otherwise, `false`.
    ///
    /// - Parameter name: The text to test.
    /// - Returns: `true` if it has no separator or zero byte and doesn't start with a dot; otherwise, `false`.
    private static func isFolderName(_ name: String) -> Bool {
        !name.hasPrefix(".") && !name.gameBytes.contains { [0, 0x2F, 0x3A, 0x5C].contains($0) }
    }
}
