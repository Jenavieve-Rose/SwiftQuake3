// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3TestSupport
import Testing

@testable import Quake3Assets

/// The RoQ decoder's colours and its handling of damaged films (T13.5).
///
/// Whole films are compared with id's `cl_cin.c` by the client's tests (`CinematicTraceTests` and
/// `RetailCinematicTests` in `Quake3ClientTests`); these check what those can't reach.
@Suite("RoQ films")
struct RoQTests {
    /// The chunk kinds a damaged film is made of, with two that no film uses.
    private static let chunkKinds: [UInt16] = RoQChunkKind.allKinds.map(\.rawValue) + [0x1000, 0xFFFF]

    @Test("Middle chroma gives near-grey from black to white, opaque")
    func greyChroma() {
        var last: UInt32 = 0
        for luma in 0...255 {
            let pixel = RoQColour.pixel(luma: UInt8(luma), first: 128, second: 128)
            let channels = [pixel & 0xFF, (pixel >> 8) & 0xFF, (pixel >> 16) & 0xFF]
            // id centres the chroma on 127.5 and doubles it, so 128 is a little off grey: red and blue up to 2 above.
            #expect((channels.max() ?? 0) - (channels.min() ?? 0) <= 2, "luma \(luma)")
            #expect(pixel >> 24 == 0xFF)
            #expect(channels[1] >= last)
            last = channels[1]
        }
        #expect(RoQColour.pixel(luma: 0, first: 128, second: 128) & 0xFF_FFFF <= 0x02_0202)
        #expect(RoQColour.pixel(luma: 255, first: 128, second: 128) & 0xFF_FFFF == 0xFF_FFFF)
    }

    @Test("A file that doesn't start with the RoQ signature isn't a film")
    func refusesOtherFiles() {
        var workspace = RoQWorkspace()
        var film = RoQDecoder()
        #expect(film.open([0x85, 0x10, 0xFF, 0xFF, 0xFF, 0xFF, 0x1E, 0x00], in: &workspace) == nil)
        #expect(film.open([], in: &workspace) == nil)
    }

    @Test("Damaged films decode to their end without a fault", arguments: 0..<40)
    func damagedFilms(seed: Int) {
        var generator = SeededGenerator(seed: UInt64(seed))
        var bytes: [UInt8] = [0x84, 0x10, 0xFF, 0xFF, 0xFF, 0xFF, 0x1E, 0x00]
        for _ in 0..<Int.random(in: 1...40, using: &generator) {
            let kind = Self.chunkKinds.randomElement(using: &generator) ?? 0
            let size = Int.random(in: 0...3_000, using: &generator)
            // The size the chunk claims is sometimes not the size it has.
            let claimed = Bool.random(using: &generator) ? size : Int.random(in: 0...70_000, using: &generator)
            bytes += [UInt8(kind & 0xFF), UInt8(kind >> 8)]
            bytes += (0..<4).map { UInt8(truncatingIfNeeded: claimed >> ($0 * 8)) }
            bytes += (0..<2).map { _ in UInt8.random(in: 0...255, using: &generator) }
            bytes += (0..<size).map { _ in UInt8.random(in: 0...255, using: &generator) }
        }
        var workspace = RoQWorkspace()
        var film = RoQDecoder()
        guard film.open(bytes, in: &workspace) != nil else { return }
        var chunks = 0
        while film.status == .play, chunks < 1_000 {
            _ = film.interrupt(in: &workspace)
            _ = film.frame(in: workspace, width: 256, height: 256)
            if film.status == .looped { film.status = .play }
            chunks += 1
        }
        #expect(chunks < 1_000)
    }
}

extension RoQChunkKind {
    /// Every kind of chunk a film has.
    fileprivate static let allKinds: [RoQChunkKind] = [
        .quadInformation, .codebook, .quadVQ, .quadJPEG, .quadHang, .soundMono, .soundStereo, .packet,
    ]
}
