// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Assets
import Quake3Foundation
import Quake3TestSupport
import Testing

/// Tests of sounds and skins by hand (T3.6).
@Suite("Sounds and skins")
struct SoundTests {
    /// Returns a WAV file.
    ///
    /// - Parameters:
    ///   - channels: The number of channels.
    ///   - bits: The bits of a sample.
    ///   - data: The samples.
    ///   - statedLength: The length the data's chunk claims, or `nil` for the true one.
    /// - Returns: The file's bytes.
    private func wave(
        channels: UInt16 = 1, bits: UInt16 = 16, data: [UInt8], statedLength: Int32? = nil
    ) -> [UInt8] {
        var builder = ByteBuilder()
        builder.append(text: "RIFF", paddedTo: 4)
        builder.append(Int32(36 + data.count))
        builder.append(text: "WAVEfmt ", paddedTo: 8)
        builder.append(Int32(16))
        builder.append(UInt16(1))
        builder.append(channels)
        builder.append(Int32(22050))
        builder.append(Int32(22050) * Int32(channels * bits / 8))
        builder.append(channels * bits / 8)
        builder.append(bits)
        builder.append(text: "data", paddedTo: 4)
        builder.append(statedLength ?? Int32(data.count))
        builder.append(bytes: data)
        return [UInt8](builder.data)
    }

    @Test("Samples of 8 bits become samples of 16, and stereo keeps its order")
    func samples() throws {
        let short = try SoundSample(contents: wave(bits: 8, data: [0, 128, 255]), file: "a.wav")
        #expect(short.samples == [-32768, 0, 32512])
        #expect(short.sampleRate == 22050)
        let stereo = try SoundSample(
            contents: wave(channels: 2, data: [1, 0, 2, 0, 0xFF, 0xFF, 0, 0x80]), file: "a.wav")
        #expect(stereo.samples == [1, 2, -1, -32768])
        #expect(stereo.frameCount == 2)
    }

    @Test("Formats the mixer has no code for, and lengths past the file, are refused")
    func refused() {
        let files = [
            wave(channels: 3, data: [0, 0, 0, 0, 0, 0]), wave(channels: 0, data: [0, 0]),
            wave(bits: 24, data: [0, 0, 0]),
            wave(data: [0, 0], statedLength: 4), wave(data: [0, 0], statedLength: -1),
            wave(data: [0, 0], statedLength: .max),
        ]
        for file in files {
            let error = #expect(throws: MalformedDataError.self) { try SoundSample(contents: file, file: "bad.wav") }
            #expect(error?.file == "bad.wav")
        }
    }

    @Test("No cut or changed byte can crash the sound decoder")
    func damage() {
        let file = wave(data: [1, 2, 3, 4])
        for count in file.indices { _ = try? SoundSample(contents: Array(file.prefix(count)), file: "cut.wav") }
        for position in file.indices {
            for value in UInt8.min...UInt8.max {
                var damaged = file
                damaged[position] = value
                _ = try? SoundSample(contents: damaged, file: "bad.wav")
            }
        }
    }

    @Test("A skin gives a part its material, and an unclosed quote ends with the file")
    func skins() {
        let skin = SkinFile(text: Array("H_Head,a.tga\nh_head,b.tga\ntag_x,\nlegs,\"c d".utf8))
        #expect(skin.materialName(forSurface: "h_head") == "a.tga")
        #expect(skin.materialName(forSurface: "legs") == "c d")
        #expect(skin.materialName(forSurface: "tag_x") == nil)
        #expect(SkinFile(text: []).surfaces.isEmpty)
    }
}
