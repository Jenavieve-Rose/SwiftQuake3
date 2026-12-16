// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3FileSystem
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Client

/// Decodes every film in id's nine archives through the port's client and compares it with id's `cl_cin.c`
/// (T13.5 with retail data).
///
/// Nothing from the game's files is pinned: `retail-roq.tsv` has, for each film in name order, the number of frames
/// and sound chunks id decoded and the size and CRC-32 of its step and rows (`roq.retail_summary` in
/// `Reference/roq.py`). `Scripts/parity.sh` leaves the whole trace in `Reference/captures/retail-roq.txt`.
@Suite("Retail cinematics", .tags(.retailData, .parity), .enabled(if: RetailData.isAvailable))
struct RetailCinematicTests {
    /// A Boolean value that indicates whether the tests are compiled with optimisation.
    private static let isOptimised: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    @Test(
        "Every retail film's frames and sound equal id's",
        .enabled(if: isOptimised, "Takes minutes without optimisation: Scripts/verify.sh runs it in a release build"))
    func matchesReference() throws {
        let replay = try CinematicReplay()
        let archives = try BaseGame.idArchiveNames.map { name in
            try ZipArchive(at: try #require(RetailData.archive(named: name)), name: name)
        }
        let names = archives.flatMap(\.entries).filter { $0.size > 0 && $0.name.lowercasedASCII.hasSuffix(".roq") }
            .map(\.name).sorted { $0.lowercasedASCII < $1.lowercasedASCII }
        let expected = try ReferenceTrace.lines(ofFixture: "retail-roq.tsv")
        #expect(names.count == expected.count)
        for (index, name) in names.enumerated() {
            let step = try #require(ReferenceTrace(lines: ["> film\t\(name)\t0"]).steps.first)
            let rows = try replay.run(step)
            var bytes: [UInt8] = []
            for line in [ReferenceTrace.line(of: [step.verb] + step.fields)] + rows.map(ReferenceTrace.line) {
                bytes += Array(line.utf8) + [UInt8(ascii: "\n")]
            }
            var checksum = CRC32()
            checksum.update(with: bytes)
            let frames = rows.count { $0.first == "frame" }
            let sounds = rows.count { $0.first == "sound" }
            let row = "film\t\(index)\t\(frames)\t\(sounds)\t\(bytes.count)\t\(checksum.value.eightHexadecimalDigits)"
            #expect(index < expected.count && Substring(row) == expected[index], "\(name)")
        }
    }
}
