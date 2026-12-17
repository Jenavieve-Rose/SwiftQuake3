// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_def.h (`aas_t`), botlib/be_aas_main.c (`AAS_Setup`, `AAS_LoadMap`, `AAS_LoadFiles`,
// `AAS_StartFrame`, `AAS_Shutdown`, `AAS_Loaded`, `AAS_Initialized`, `AAS_Time`), botlib/be_aas_entity.c
// (`AAS_ResetEntityLinks`, `AAS_InvalidateEntities`, `AAS_UnlinkInvalidEntities`)

public import Quake3FileSystem
public import Quake3Foundation

/// The area awareness system of one map: its areas, the map's entities, and the game's entities linked into the
/// areas (`aas_t`, `be_aas_def.h`).
///
/// id's library kept all of this in the global `aasworld`; here it is one value (audit A14.3), which the bot library
/// owns. The game sets it up once (``setUp(maximumClients:maximumEntities:)``), loads each map
/// (``loadMap(_:mapChecksum:maximumLinks:files:engine:)``), starts each frame (``startFrame(time:)``) and updates the
/// entities in it (``updateEntity(_:state:engine:)``); the bots ask it where things are: the area round a point
/// (``areaNumber(at:engine:)``), how far a player's box can go through the areas
/// (``traceClientBox(from:to:presence:passEntity:engine:)``), and which entities are where. Its calls that print
/// take the engine (``BotLibraryImport``) for that call alone.
///
/// Routing (`AASRouting`, chunk 14.4) is made by ``startFrame(time:engine:)`` on the first frame after a map loads,
/// which marks the map ``isInitialized``; ``startFrame(time:)`` alone leaves it as it is. The bots then ask for routes
/// (``route(fromArea:origin:toArea:flags:engine:)``).
///
/// ```swift
/// var world = AASWorld()
/// world.setUp(maximumClients: 64, maximumEntities: 1024)
/// let status = try world.loadMap("q3dm1", mapChecksum: "1944137255", maximumLinks: 6144, files: files, engine: engine)
/// world.startFrame(time: 0.1)
/// let area = world.areaNumber(at: origin, engine: engine)
/// ```
public struct AASWorld: Sendable {
    /// The number of the world entity, which is never linked into areas (`ENTITYNUM_WORLD`).
    static let worldEntity: Int32 = 1022

    /// The loaded file's records, empty when none is loaded.
    public internal(set) var file = AASFile()

    /// The map's entities, read from its entity text (`bspworld`).
    public internal(set) var bspEntities = BSPEntities()

    /// The game's entities, ``maximumEntities`` of them (`entities`).
    public internal(set) var entities: [AASEntity] = []

    /// The links of entities into areas (`linkheap`, `arealinkedentities`).
    var links = AASLinkHeap()

    /// The library's time, from the last frame started, in seconds (`time`).
    public internal(set) var time: Float = 0

    /// The number of frames started since setup (`numframes`).
    public internal(set) var frameCount: Int32 = 0

    /// A Boolean value that indicates whether a file is loaded (`loaded`).
    public internal(set) var isLoaded = false

    /// A Boolean value that indicates whether the loaded map is ready for bots: its reachabilities, clusters and
    /// routing made (`initialized`).
    public var isInitialized = false

    /// The name of the last map asked for (`mapname`).
    public internal(set) var mapName = ""

    /// The path of the last file loaded, as `maps/<name>.aas` (`filename`).
    public internal(set) var fileName = ""

    /// The map's checksum that the last file read was checked against (`bspchecksum`).
    public internal(set) var bspChecksum: Int32 = 0

    /// The number of clients the library keeps state for, from setup (`maxclients`).
    public internal(set) var maximumClients: Int32 = 0

    /// The number of entities the library keeps state for, from setup (`maxentities`).
    public internal(set) var maximumEntities: Int32 = 0

    /// A Boolean value that indicates whether the library prints its developer messages (`bot_developer`).
    public var isDeveloper = false

    /// The physics and routing costs, read from the library's variables when a map loads (`aassettings`,
    /// `AAS_InitSettings`).
    public var settings = AASSettings()

    /// The routing tables and caches of the loaded map (the routing fields of `aas_t`), made on the first frame
    /// after the map loads (`AAS_InitRouting`) and thrown away when the next loads.
    public internal(set) var routing = AASRouting()

    /// The library variables routing reads: the cache bound and the forced computations.
    public var routingVariables = AASRoutingVariables()

    /// The work of making the map's reachabilities, clusters and file again, carried from frame to frame.
    var construction = AASConstruction()

    /// Creates a system with nothing set up or loaded.
    public init() {}

    /// Sets the system up for the game's clients and entities (`AAS_Setup`).
    ///
    /// Every entity starts cleared and not valid, and the frame count starts again.
    ///
    /// - Parameters:
    ///   - maximumClients: The library's `maxclients` variable (default 128).
    ///   - maximumEntities: The library's `maxentities` variable (default 1024).
    public mutating func setUp(maximumClients: Int32, maximumEntities: Int32) {
        self.maximumClients = maximumClients
        self.maximumEntities = maximumEntities
        entities = Array(repeating: AASEntity(), count: Int(max(0, maximumEntities)))
        invalidateEntities()
        frameCount = 0
    }

    /// Loads a map's entities and its area awareness file (`AAS_LoadMap`, `AAS_LoadFiles`).
    ///
    /// The entities lose their links first, then the entity text is read and `maps/<name>.aas` loaded. On success
    /// the link heap is freed and the areas' lists emptied. The last map's routing is thrown away first, and the new
    /// map's reachabilities readied after (``initializeReachability(files:engine:)``); its routing is made on the next frame
    /// (``startFrame(time:engine:)``).
    ///
    /// ```swift
    /// let status = try world.loadMap("q3dm1", mapChecksum: "1944137255", maximumLinks: 6144, files: files,
    ///     engine: engine)
    /// ```
    ///
    /// - Parameters:
    ///   - name: The map's name, without `maps/` or an extension.
    ///   - mapChecksum: The library's `sv_mapChecksum` variable: the checksum of the map's BSP file as text.
    ///   - maximumLinks: The library's `max_aaslinks` variable (default 6144), read only when the heap is first made.
    ///   - files: Where the file is read from.
    ///   - engine: The engine, for the entity text and messages.
    /// - Returns: The status: ``BotLibraryStatus/noError`` or why the file was refused.
    /// - Throws: `EngineError.drop` when the file system fails, as id's would.
    public mutating func loadMap(
        _ name: String, mapChecksum: String, maximumLinks: Int32, files: GameFileSystem, engine: some BotLibraryImport
    ) throws(EngineError) -> BotLibraryStatus {
        isInitialized = false
        freeRouting()
        mapName = name
        for index in entities.indices { entities[index].firstAreaLink = nil }
        bspEntities = BSPEntities(text: engine.entityText, engine: engine)
        let path = "maps/\(name).aas"
        let status = try loadFile(path, mapChecksum: mapChecksum, files: files, engine: engine)
        guard status == .noError else {
            isLoaded = false
            return status
        }
        engine.print(.message, "loaded \(path)\n")
        fileName = path
        links.reset(capacity: Int(maximumLinks))
        links.areaHeads = Array(repeating: nil, count: file.areas.count)
        initializeReachability(files: files, engine: engine)
        return .noError
    }

    /// Starts a frame: the time, then entities the game didn't update in the last frame unlinked, and every entity
    /// marked not valid (`AAS_StartFrame`).
    ///
    /// `AAS_ContinueInit`, which makes the routing on the first frame, is in ``startFrame(time:engine:)``.
    ///
    /// ```swift
    /// world.startFrame(time: levelTime)
    /// ```
    ///
    /// - Parameter time: The level's time in seconds.
    /// - Returns: ``BotLibraryStatus/noError``.
    @discardableResult
    public mutating func startFrame(time: Float) -> BotLibraryStatus {
        self.time = time
        for index in entities.indices where !entities[index].info.isValid {
            links.unlink(from: entities[index].firstAreaLink)
            entities[index].firstAreaLink = nil
        }
        invalidateEntities()
        frameCount += 1
        return .noError
    }

    /// Throws everything away, the link heap too, and prints that it did (`AAS_Shutdown`).
    ///
    /// - Parameter engine: Where the message is printed.
    public mutating func shutDown(engine: some BotLibraryImport) {
        let isDeveloper = isDeveloper
        self = AASWorld()
        self.isDeveloper = isDeveloper
        engine.print(.message, "AAS shutdown.\n")
    }

    /// Marks every entity not valid and gives it its number (`AAS_InvalidateEntities`).
    mutating func invalidateEntities() {
        for index in entities.indices {
            entities[index].info.isValid = false
            entities[index].info.number = Int32(index)
        }
    }
}
