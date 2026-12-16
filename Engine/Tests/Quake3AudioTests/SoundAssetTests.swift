// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import Quake3Assets
import Testing

@testable import Quake3Audio

/// The samples PHASE's sound assets are given: 32-bit floats from -1 to 1, one channel after the other.
///
/// PHASE took 16-bit integer assets without scaling them, so every sound in the app played as a full-scale square
/// wave; a screen recording of the menus showed 2,400 of each 2,400 samples at ±32,767. These tests pin the
/// conversion that replaced them.
@Suite("PHASE sound assets")
struct SoundAssetTests {
    /// Returns the floats of an asset's bytes, read as 32-bit little-endian values.
    ///
    /// - Parameter data: The bytes ``PHASEAudioOutput/bytes(of:)`` made.
    /// - Returns: The values, in the order of the bytes.
    static func floats(_ data: Data) -> [Float] {
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count - 3, by: 4).map { offset in
            let bits = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << ($1 * 8) }
            return Float(bitPattern: bits)
        }
    }

    @Test("A mono sound's samples become floats scaled to -1…1")
    func monoIsScaled() {
        let sample = SoundSample(sampleRate: 22_050, channelCount: 1, samples: [0, 16_384, -16_384, 32_767, -32_768])
        let values = Self.floats(PHASEAudioOutput.bytes(of: sample))
        #expect(values == [0, 0.5, -0.5, 32_767 / 32_768, -1])
    }

    @Test("A stereo sound's channels come one after the other")
    func stereoIsPlanar() {
        let sample = SoundSample(sampleRate: 22_050, channelCount: 2, samples: [8_192, -8_192, 16_384, -16_384])
        let values = Self.floats(PHASEAudioOutput.bytes(of: sample))
        #expect(values == [0.25, 0.5, -0.25, -0.5])
    }
}
