// SPDX-License-Identifier: GPL-2.0-or-later
//
// Ported from: botlib/be_aas_file.c (`AAS_LoadAASFile`, `AAS_LoadAASLump`, `AAS_DumpAASData`),
// botlib/be_aas_main.c (`AAS_Error`)

import Quake3FileSystem
import Quake3Foundation

extension AASWorld {
    /// Reads an area awareness file in place of the loaded one (`AAS_LoadAASFile`).
    ///
    /// The steps and messages are id's: the old file goes first; a missing file, a wrong identifier or version,
    /// or a checksum that isn't the map's refuses the file with a fatal message. Versions 4 and 5 are read, and a
    /// version 5 header is unscrambled first (``AASFile/unscrambled(_:)``). Lumps are read in the header's order,
    /// each where the last ended unless the header says otherwise: then a warning, and a seek, which a file in an
    /// archive refuses for any offset but 0, as id's `FS_Seek` did. A lump the file cuts short reads as zeros. The
    /// world records ``bspChecksum`` once the version is accepted, and is ``isLoaded`` only when every lump is read.
    ///
    /// - Parameters:
    ///   - path: The file's path, `maps/<name>.aas`.
    ///   - mapChecksum: The library's `sv_mapChecksum` variable, read as `atoi` reads it.
    ///   - files: Where the file is read from.
    ///   - engine: Where messages are printed.
    /// - Returns: The status: ``BotLibraryStatus/noError``, or why the file was refused.
    /// - Throws: `EngineError.drop` when the file system fails.
    mutating func loadFile(
        _ path: String, mapChecksum: String, files: GameFileSystem, engine: some BotLibraryImport
    ) throws(EngineError) -> BotLibraryStatus {
        engine.print(.message, "trying to load \(path)\n")
        dumpFile()
        guard let (handle, _) = try files.open(path, for: .reading) else {
            engine.print(.fatal, "can't open \(path)\n")
            return .cannotOpenAASFile
        }
        defer { files.close(handle) }
        var header = try files.read(upTo: AASFile.headerSize, from: handle)
        header += Array(repeating: 0, count: AASFile.headerSize - header.count)
        var decoder = LumpDecoder(bytes: header)
        guard decoder.integer() == AASFile.identifier else {
            engine.print(.fatal, "\(path) is not an AAS file\n")
            return .wrongAASFileIdentifier
        }
        let version = decoder.integer()
        guard version == AASFile.version || version == AASFile.oldVersion else {
            engine.print(.fatal, "aas file \(path) is version \(version), not \(AASFile.version)\n")
            return .wrongAASFileVersion
        }
        if version == AASFile.version { header = AASFile.unscrambled(header) }
        decoder = LumpDecoder(bytes: Array(header[8...]))
        bspChecksum = mapChecksum.integerPrefix
        guard decoder.integer() == bspChecksum else {
            engine.print(.fatal, "aas file \(path) is out of date\n")
            return .wrongAASFileVersion
        }
        var lastOffset = AASFile.headerSize
        for lump in AASFileLump.allCases {
            let offset = Int(decoder.integer())
            let length = Int(decoder.integer())
            guard length > 0 else {
                file.store(lump, bytes: [], length: length)
                continue
            }
            if offset != lastOffset {
                engine.print(.warning, "AAS file not sequentially read\n")
                if try files.seek(handle, to: offset, from: .start) != 0 {
                    engine.print(.fatal, "can't seek to aas lump\n")
                    dumpFile()
                    return .cannotReadAASLump
                }
            }
            file.store(lump, bytes: try files.read(upTo: length, from: handle), length: length)
            lastOffset += length
        }
        isLoaded = true
        return .noError
    }

    /// Throws the loaded file away (`AAS_DumpAASData`).
    mutating func dumpFile() {
        file = AASFile()
        isLoaded = false
        isInitialized = false
    }
}
