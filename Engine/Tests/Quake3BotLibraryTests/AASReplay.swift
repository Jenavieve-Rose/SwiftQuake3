// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3BotLibrary
import Quake3Collision
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

/// The port's area awareness system, run by the steps of a capture and written as the rows
/// `Reference/id/bots_navigation.c` writes for id's.
///
/// The system is set up, loaded and asked exactly as the capture's verbs ask id's; the queries' rows are made in
/// ``AASReplay+Queries.swift``. Text the system prints becomes a `print` row before the next row and at the end of
/// each step, as the harness's `FlushPrints` does.
///
/// ```swift
/// var replay = AASReplay(files: files) { path in try assets.map(at: path) }
/// for step in trace.steps where step.verb != "mount" { #expect(try replay.run(step) == step.rows) }
/// ```
struct AASReplay: ~Copyable {
    /// Where the area awareness files are read from.
    let files: GameFileSystem

    /// Returns a map by its path.
    private let loadMap: (String) throws -> BSPFile

    /// The engine the system calls.
    let engine = CollisionBotImport()

    /// The system.
    var world = AASWorld()

    /// The library's `max_aaslinks` variable.
    private var maximumLinks: Int32 = 6144

    /// The library's variables the script sets with `botvar`, which the movement settings are read from.
    var variables = LibraryVariables()

    /// The rows of the step being run.
    var rows: [[String]] = []

    /// The library's `rand`, Windows' generator, which `botrandom` seeds (`Sq3_BotRandom`, `Reference/id/bots.c`).
    var libraryRandom = WindowsRandom()

    /// Creates a replay.
    ///
    /// - Parameters:
    ///   - files: Where the area awareness files are read from.
    ///   - loadMap: Returns a map by its path.
    init(files: GameFileSystem, loadMap: @escaping (String) throws -> BSPFile) {
        self.files = files
        self.loadMap = loadMap
    }

    /// Runs a step.
    ///
    /// - Parameter step: A step of a capture.
    /// - Returns: The rows id's code gives when the port agrees with it.
    /// - Throws: The decoder's or file system's error.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        rows = []
        switch step.verb {
        case "botvar" where step.field(0) == "max_aaslinks": maximumLinks = Int32(step.number(1))
        case "botvar": variables.set(step.field(0), to: step.field(1))
        case "botrandom": libraryRandom = WindowsRandom(seed: UInt32(step.field(0)) ?? 0)
        case "aassetup":
            world.setUp(maximumClients: 128, maximumEntities: 1024)
            write(["aassetup", "0"])
        case "loadmap": try load(step.field(0))
        case "aasload":
            let checksum =
                step.field(1).isEmpty ? engine.map.map { String(Int32(bitPattern: $0.checksum)) } ?? "0" : step.field(1)
            world.routingVariables = AASRoutingVariables(variables: &variables)
            let status = try world.loadMap(
                step.field(0), mapChecksum: checksum, maximumLinks: maximumLinks,
                files: files, engine: engine)
            // AAS_LoadMap reads the movement settings once the files load (be_aas_main.c).
            if status == .noError { world.settings = AASSettings(variables: &variables) }
            write(["aasload", String(status.rawValue)])
        case "aaslumps": writeLumps()
        case "aasdump": dump(AASFileLump(rawValue: step.number(0)) ?? .boundingBoxes)
        case "aasframe":
            if world.isLoaded { world.isInitialized = true }
            write(["aasframe", String(world.startFrame(time: step.field(0).floatPrefix).rawValue)])
        case "aaspoints": points(seed: step.number(0), count: step.number(1))
        case "aastraces":
            traces(seed: step.number(0), count: step.number(1), presence: step.number(2), passEntity: step.number(3))
        case "aasareas": traceAreas(seed: step.number(0), count: step.number(1), maximum: step.number(2))
        case "aasboxes": boxes(seed: step.number(0), count: step.number(1))
        case "aasinfo": information(seed: step.number(0), count: step.number(1))
        case "aasfaces": faces(seed: step.number(0), count: step.number(1))
        case "aasentities": updateEntities(seed: step.number(0), count: step.number(1), maximum: step.number(2))
        case "aasentity": entity(Int32(step.number(0)))
        case "aasepairs": entityPairs()
        case "aasshutdown": world.shutDown(engine: engine)
        default: if !runRouting(step), !runConstruction(step) { runMovement(step) }
        }
        flush()
        return rows
    }

    /// Writes what the system printed as a `print` row, if it printed anything (`FlushPrints`).
    mutating func flush() {
        let printed = engine.takePrinted()
        if !printed.isEmpty { rows.append(["print", printed]) }
    }

    /// Writes a row after what the system printed before it (`WriteRow`).
    ///
    /// - Parameter row: The row's fields.
    mutating func write(_ row: [String]) {
        flush()
        rows.append(row)
    }

    /// Loads a map's collision and entity text, and writes the collision capture's row for it.
    ///
    /// - Parameter path: The map's path.
    /// - Throws: The decoder's error.
    private mutating func load(_ path: String) throws {
        let file = try loadMap(path)
        let map = try CollisionMap(file)
        engine.map = map
        engine.entityText = String(gameBytes: Array(file.entityText.prefix { $0 != 0 }))
        let sizes = [map.modelCount, map.clusterCount, map.areaCount, map.leafs.count, map.patches.count]
        write(["map", map.checksum.eightHexadecimalDigits] + sizes.map(String.init))
    }

    /// Writes the loaded file's state and, when it is loaded, each lump's count and the CRC-32 of its fields.
    private mutating func writeLumps() {
        write(["aasfile", world.isLoaded ? "1" : "0", String(world.bspChecksum), world.fileName])
        guard world.isLoaded else { return }
        for lump in AASFileLump.allCases {
            var checksum = CRC32()
            for record in 0..<world.file.count(of: lump) {
                checksum.update(with: Self.words(of: lump, record: record, in: world.file).flatMap(Self.bytes))
            }
            let digits = world.file.count(of: lump) == 0 ? "00000000" : checksum.value.eightHexadecimalDigits
            write(["lump", String(lump.rawValue), String(world.file.count(of: lump)), digits])
        }
    }

    /// Writes every record of a lump as its fields in hexadecimal.
    ///
    /// - Parameter lump: The lump.
    private mutating func dump(_ lump: AASFileLump) {
        for record in 0..<world.file.count(of: lump) {
            let words = Self.words(of: lump, record: record, in: world.file).map { String($0, radix: 16) }
            write(["record", String(lump.rawValue), String(record), words.joined(separator: " ")])
        }
    }

    /// Returns a word's four bytes, the lowest first.
    ///
    /// - Parameter word: The word.
    /// - Returns: The bytes.
    private static func bytes(of word: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: word >> ($0 * 8)) }
    }

    /// Returns a record's fields as 32-bit words in the order id's structure has them (`LumpWords`).
    ///
    /// - Parameters:
    ///   - lump: The lump.
    ///   - record: The record's index.
    ///   - file: The file.
    /// - Returns: The words: integers as their bits, floats as theirs.
    static func words(of lump: AASFileLump, record: Int, in file: AASFile) -> [UInt32] {
        let integer = { (value: Int32) in UInt32(bitPattern: value) }
        let vector = { (value: Vector3) in [value.x.bitPattern, value.y.bitPattern, value.z.bitPattern] }
        switch lump {
        case .boundingBoxes:
            let box = file.boundingBoxes[record]
            return [integer(box.presence.rawValue), integer(box.flags)] + vector(box.mins) + vector(box.maxs)
        case .vertexes: return vector(file.vertexes[record])
        case .planes:
            let plane = file.planes[record]
            return vector(plane.normal) + [plane.distance.bitPattern, integer(plane.type)]
        case .edges: return [integer(file.edges[record].start), integer(file.edges[record].end)]
        case .edgeIndex: return [integer(file.edgeIndex[record])]
        case .faces:
            let face = file.faces[record]
            return [face.plane, face.flags.rawValue, face.edgeCount, face.firstEdge, face.frontArea, face.backArea]
                .map(integer)
        case .faceIndex: return [integer(file.faceIndex[record])]
        case .areas:
            let area = file.areas[record]
            return [area.number, area.faceCount, area.firstFace].map(integer) + vector(area.mins) + vector(area.maxs)
                + vector(area.center)
        case .areaSettings:
            let settings = file.areaSettings[record]
            return [
                settings.contents.rawValue, settings.flags.rawValue, settings.presence.rawValue, settings.cluster,
                settings.clusterAreaNumber, settings.reachableAreaCount, settings.firstReachableArea,
            ].map(integer)
        case .reachabilities:
            let reach = file.reachabilities[record]
            return [reach.area, reach.face, reach.edge].map(integer) + vector(reach.start) + vector(reach.end)
                + [integer(reach.travelType), UInt32(reach.travelTime)]
        case .nodes: return [file.nodes[record].plane, file.nodes[record].front, file.nodes[record].back].map(integer)
        case .portals:
            let portal = file.portals[record]
            return [
                portal.area, portal.frontCluster, portal.backCluster, portal.frontClusterAreaNumber,
                portal.backClusterAreaNumber,
            ].map(integer)
        case .portalIndex: return [integer(file.portalIndex[record])]
        case .clusters:
            let cluster = file.clusters[record]
            return [cluster.areaCount, cluster.reachabilityAreaCount, cluster.portalCount, cluster.firstPortal]
                .map(integer)
        }
    }
}
