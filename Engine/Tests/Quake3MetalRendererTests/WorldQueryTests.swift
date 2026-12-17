// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Client
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3MetalRenderer

/// Checks the world questions the Metal renderer answers itself since its recording stand-in went: the map's entity
/// text (`R_GetEntityToken`), the potentially visible set (`R_inPVS`) and a second map load.
///
/// The ``RecordingRenderer`` answers them as the client's traces, which match id's, pin down; the Metal renderer must
/// give the same answers on retail maps.
@Suite(
    "World queries", .tags(.gpu, .retailData), .serialized,
    .enabled(if: GPUSupport.device != nil && RetailData.isAvailable, "Needs a Metal 4 GPU and the retail data"))
struct WorldQueryTests {
    /// The maps checked.
    static let maps = ["maps/q3dm1.bsp", "maps/q3dm17.bsp", "maps/q3tourney2.bsp"]

    /// Returns a recording renderer with `map` loaded, over the probe's files.
    ///
    /// - Parameters:
    ///   - probe: The probe whose files are read.
    ///   - map: The map's path.
    /// - Returns: The renderer.
    /// - Throws: Whatever loading the map throws.
    static func recordingRenderer(for probe: WorldViewProbe, map: String) throws -> RecordingRenderer {
        let renderer = RecordingRenderer(files: probe.scene.assets.files, recording: CallRecording())
        _ = renderer.beginRegistration()
        try renderer.loadWorld(map)
        return renderer
    }

    @Test("Entity tokens equal the recording renderer's, twice round", arguments: maps)
    func entityTokens(map: String) throws {
        let probe = try WorldViewProbe(map: map, width: 64, height: 64)
        let reference = try Self.recordingRenderer(for: probe, map: map)
        var tokens = 0
        var rounds = 0
        while rounds < 2 {
            let capacity = tokens % 7 == 0 ? 4 : 1_024
            let ported = probe.scene.nextEntityToken(capacity: capacity)
            let expected = reference.nextEntityToken(capacity: capacity)
            try #require(ported == expected, "token \(tokens)")
            tokens += 1
            if !ported.isFound { rounds += 1 }
        }
        #expect(tokens > 100)
    }

    @Test("The potentially visible set equals the recording renderer's", arguments: maps)
    func potentiallyVisibleSet(map: String) throws {
        let probe = try WorldViewProbe(map: map, width: 64, height: 64)
        let reference = try Self.recordingRenderer(for: probe, map: map)
        let bounds = try #require(probe.scene.world?.submodels.first?.bounds)
        var random = SeededGenerator(seed: 17)
        /// Returns a point anywhere in the map's box, or a little outside it.
        func point() -> Vector3 {
            Vector3(
                Float.random(in: (bounds.minimum.x - 64)...(bounds.maximum.x + 64), using: &random),
                Float.random(in: (bounds.minimum.y - 64)...(bounds.maximum.y + 64), using: &random),
                Float.random(in: (bounds.minimum.z - 64)...(bounds.maximum.z + 64), using: &random))
        }
        var visible = 0
        for _ in 0..<20_000 {
            let first = point()
            let second = point()
            let isVisible = probe.scene.isInPotentiallyVisibleSet(first, second)
            try #require(isVisible == reference.isInPotentiallyVisibleSet(first, second), "\(first) to \(second)")
            if isVisible { visible += 1 }
        }
        #expect(visible > 0 && visible < 20_000)
    }

    @Test("A second map load without a registration between stops, as id's did")
    func redundantLoad() throws {
        let probe = try WorldViewProbe(width: 64, height: 64)
        #expect(throws: EngineError.drop("ERROR: attempted to redundantly load world map\n")) {
            try probe.scene.loadWorld("maps/q3dm17.bsp")
        }
        _ = probe.scene.beginRegistration()
        try probe.scene.loadWorld("maps/q3dm17.bsp")
        #expect(probe.scene.nextEntityToken(capacity: 1_024) == ("{", true))
    }
}
