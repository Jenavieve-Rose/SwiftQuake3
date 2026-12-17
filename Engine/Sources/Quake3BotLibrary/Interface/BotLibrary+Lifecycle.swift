// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_interface.c (`Export_BotLibSetup`, `Export_BotLibShutdown`, `Export_BotLibVarSet`,
// `Export_BotLibVarGet`)

public import Quake3Foundation

extension BotLibrary {
    /// Sets the library up: its limits, then each part in id's order, area awareness, elementary actions, weapons,
    /// goals, chat and movement (`Export_BotLibSetup`).
    ///
    /// The game calls it from its own setup, after setting the library's variables. Setting up a library that is
    /// set up starts it again.
    ///
    /// ```swift
    /// let status = try library.setUp(world: world)
    /// ```
    ///
    /// - Parameter world: The world, where messages are printed.
    /// - Returns: ``BotLibraryStatus/noError``, or the first part's failure.
    /// - Throws: Nothing now; kept so the callers' error handling needn't change.
    public mutating func setUp(world: some BotLibraryImport) throws(EngineError) -> BotLibraryStatus {
        developer = Int32(truncatingLikeX86: Double(variables.value(of: "bot_developer")))
        isSetUp = false
        maximumClients = 0
        maximumEntities = 0
        world.print(.message, "------- BotLib Initialization -------\n")
        maximumClients = Int32(truncatingLikeX86: Double(variables.value("maxclients", default: "128")))
        maximumEntities = Int32(truncatingLikeX86: Double(variables.value("maxentities", default: "1024")))
        let navigationStatus = setUpNavigation(world: world)
        guard navigationStatus == .noError else { return navigationStatus }
        actions = ElementaryActions(clientCount: Int(maximumClients))
        var status = setUpWeapons(world: world)
        if status == .noError { status = setUpGoals(world: world) }
        if status == .noError { status = setUpChat(world: world) }
        if status == .noError { status = setUpMovement(world: world) }
        guard status == .noError else { return status }
        isSetUp = true
        return .noError
    }

    /// Shuts the library down: the AI's parts, the area awareness system, the elementary actions, the variables
    /// and the precompiler's global definitions (`Export_BotLibShutdown`).
    ///
    /// - Parameter world: The world, where an early call's error is printed.
    /// - Returns: ``BotLibraryStatus/noError``, or ``BotLibraryStatus/libraryNotSetUp`` when it wasn't set up.
    /// - Throws: Nothing now; kept so the callers' error handling needn't change.
    public mutating func shutDown(world: some BotLibraryImport) throws(EngineError) -> BotLibraryStatus {
        guard checkSetUp("BotLibShutdown", world: world) else { return .libraryNotSetUp }
        shutDownChat(world: world)
        shutDownMovement()
        shutDownGoals(world: world)
        shutDownWeapons(world: world)
        shutDownWeights()
        shutDownCharacters()
        navigation.shutDown(engine: world)
        actions = ElementaryActions()
        variables.removeAll()
        precompiler.removeAllGlobalDefines()
        isSetUp = false
        return .noError
    }

    /// Sets one of the library's variables, making it when there is none (`Export_BotLibVarSet`).
    ///
    /// The library need not be set up: the game sets the variables first.
    ///
    /// ```swift
    /// library.setVariable("sv_mapChecksum", to: "1944168999")
    /// ```
    ///
    /// - Parameters:
    ///   - name: The variable's name, which is compared ignoring case.
    ///   - text: Its new text.
    /// - Returns: ``BotLibraryStatus/noError``.
    @discardableResult
    public mutating func setVariable(_ name: String, to text: String) -> BotLibraryStatus {
        variables.set(name, to: text)
        return .noError
    }

    /// Returns one of the library's variables cut to a buffer, as the game reads it (`Export_BotLibVarGet`).
    ///
    /// - Parameters:
    ///   - name: The variable's name, which is compared ignoring case.
    ///   - capacity: The size of the game's buffer in bytes, its last byte kept for the end of the text.
    /// - Returns: The text, empty for a variable there isn't, at most `capacity` − 1 bytes long.
    public func variable(_ name: String, capacity: Int) -> String {
        String(gameBytes: variables.text(of: name).gameBytes.prefix(max(capacity - 1, 0)))
    }
}
