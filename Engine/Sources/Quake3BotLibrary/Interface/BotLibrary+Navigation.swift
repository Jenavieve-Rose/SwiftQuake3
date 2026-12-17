// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_interface.c (`Export_BotLibStartFrame`, `Export_BotLibLoadMap`,
// `Export_BotLibUpdateEntity`, `BotExportTest`), botlib/be_aas_main.c (`AAS_Setup`, `AAS_LoadMap`,
// `AAS_StartFrame`, `AAS_Shutdown`)

public import Quake3Foundation

extension BotLibrary {
    /// A Boolean value that indicates whether a map's areas are loaded and ready for bots (`AAS_Initialized`).
    ///
    /// The game asks it whenever a player joins, with bots or without. It turns true at the first frame after a
    /// map's areas load, when the routing is made (`AAS_ContinueInit`).
    public var isNavigationInitialized: Bool { navigation.isInitialized }

    /// Sets up the area awareness system: its entities, for the `maxclients` and `maxentities` variables
    /// (`AAS_Setup`, `be_aas_main.c`).
    ///
    /// - Parameter world: The world.
    /// - Returns: ``BotLibraryStatus/noError``.
    mutating func setUpNavigation(world: some BotLibraryImport) -> BotLibraryStatus {
        let clients = AASWorld.truncatedInt32(variables.value("maxclients", default: "128"))
        let entities = AASWorld.truncatedInt32(variables.value("maxentities", default: "1024"))
        _ = variables.variable("saveroutingcache", default: "0")
        navigation.setUp(maximumClients: clients, maximumEntities: entities)
        navigation.isDeveloper = developer != 0
        return .noError
    }

    /// Starts one of the library's frames: the area awareness system's time and entities, and the routing the
    /// first frame after a map makes (`Export_BotLibStartFrame`, `AAS_StartFrame`).
    ///
    /// ```swift
    /// _ = try library.startFrame(time: 12.5, world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - time: The level's time in seconds.
    ///   - world: The world.
    /// - Returns: The status, ``BotLibraryStatus/libraryNotSetUp`` before setup.
    /// - Throws: `EngineError` when the routing fails.
    public mutating func startFrame(time: Float, world: some BotLibraryImport) throws(EngineError) -> BotLibraryStatus {
        guard checkSetUp("BotStartFrame", world: world) else { return .libraryNotSetUp }
        areaTime = time
        return navigation.startFrame(time: time, engine: world)
    }

    /// Loads a map's areas and the level's items and movers for the bots (`Export_BotLibLoadMap`, `AAS_LoadMap`).
    ///
    /// The map's checksum comes from the `sv_mapChecksum` variable the game sets; the movement settings are read
    /// once the files load, as `AAS_InitSettings` does.
    ///
    /// ```swift
    /// let status = try library.loadMap("q3dm1", world: world)
    /// ```
    ///
    /// - Parameters:
    ///   - mapName: The map's name, without `maps/` or `.aas`.
    ///   - world: The world.
    /// - Returns: The status, ``BotLibraryStatus/libraryNotSetUp`` before setup.
    /// - Throws: `EngineError` when the file system fails or a forced computation isn't possible.
    public mutating func loadMap(_ mapName: String, world: some BotLibraryImport) throws(EngineError)
        -> BotLibraryStatus
    {
        guard checkSetUp("BotLoadMap", world: world) else { return .libraryNotSetUp }
        world.print(.message, "------------ Map Loading ------------\n")
        navigation.routingVariables = AASRoutingVariables(variables: &variables)
        let links = AASWorld.truncatedInt32(variables.value("max_aaslinks", default: "6144"))
        let status = try navigation.loadMap(
            mapName, mapChecksum: variables.text(of: "sv_mapChecksum"), maximumLinks: links, files: files,
            engine: world)
        guard status == .noError else { return status }
        navigation.settings = AASSettings(variables: &variables)
        initializeLevelItems(world: world)
        setBrushModelTypes(world: world)
        world.print(.message, "-------------------------------------\n")
        return .noError
    }

    /// Gives the area awareness system an entity's state for this frame (`Export_BotLibUpdateEntity`,
    /// `AAS_UpdateEntity`).
    ///
    /// - Parameters:
    ///   - entity: The entity's number.
    ///   - state: Its state, or `nil` to take it out of the world.
    ///   - world: The world.
    /// - Returns: The status: ``BotLibraryStatus/libraryNotSetUp`` before setup, and
    ///   ``BotLibraryStatus/invalidEntityNumber`` for a number out of range.
    public mutating func updateEntity(_ entity: Int32, state: BotEntityState?, world: some BotLibraryImport)
        -> BotLibraryStatus
    {
        guard checkSetUp("BotUpdateEntity", world: world) else { return .libraryNotSetUp }
        guard isValidEntity(entity, "BotUpdateEntity", world: world) else { return .invalidEntityNumber }
        return navigation.updateEntity(entity, state: state, engine: world)
    }

    /// Runs the library's debugging test, which the release library leaves out (`BotExportTest`).
    ///
    /// id's library ran its test only in a build with `DEBUG`; the release build the game shipped with answers 0
    /// and does nothing.
    ///
    /// - Returns: 0.
    public func test() -> Int32 { 0 }
}
