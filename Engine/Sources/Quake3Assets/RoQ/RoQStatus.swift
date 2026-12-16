// SPDX-License-Identifier: GPL-2.0-or-later
// Ported from id Software's Quake III Arena 1.32b `code/client/cl_cin.c` and `code/game/q_shared.h` (`e_status`).

/// Where a film is in its playing (`e_status`, `q_shared.h`).
///
/// A ``RoQDecoder`` sets it as its chunks run out or loop, and the client's cinematic code reads it to decide whether
/// to read more, start again or close the film. The raw values are id's, which the modules receive from
/// `CIN_RunCinematic` and `CIN_StopCinematic`.
///
/// ```swift
/// while decoder.status == .play { _ = decoder.interrupt(in: &workspace) }
/// ```
public enum RoQStatus: Int32, Sendable {
    /// Nothing more is read: the film has not started, has been closed, or holds its last frame (`FMV_IDLE`).
    case idle = 0

    /// The film is playing (`FMV_PLAY`).
    case play = 1

    /// The film has ended, was stopped, or can't be read (`FMV_EOF`).
    case endOfFile = 2

    /// A value of id's that `cl_cin.c` never sets (`FMV_ID_BLT`).
    case idBlit = 3

    /// A value of id's that `cl_cin.c` never sets (`FMV_ID_IDLE`).
    case idIdle = 4

    /// The film has just started again from its first chunk (`FMV_LOOPED`).
    case looped = 5

    /// A value of id's that `cl_cin.c` never sets (`FMV_ID_WAIT`).
    case idWait = 6
}

/// The kinds of chunk in a RoQ film, by the identifier at the start of each chunk's header (`cl_cin.c`).
///
/// A film is an 8-byte header, then chunks. Each chunk has an 8-byte header: the identifier (2 bytes), the size of
/// its data (4 bytes, of which id reads 3), and an argument (2 bytes) whose meaning depends on the kind; then the
/// data. An identifier that isn't one of these ends the film.
///
/// ```swift
/// if RoQChunkKind(rawValue: identifier) == .codebook { … }
/// ```
public enum RoQChunkKind: UInt16, Sendable {
    /// The frame's size in pixels, and the largest and smallest blocks (`ROQ_QUAD_INFO`).
    case quadInformation = 0x1001

    /// The 2×2 and 4×4 cells of the next frames, in YCbCr; the argument holds how many of each (`ROQ_CODEBOOK`).
    case codebook = 0x1002

    /// A frame: codes that copy cells or move parts of the previous frame; the argument is the motion's mean
    /// (`ROQ_QUAD_VQ`).
    case quadVQ = 0x1011

    /// A JPEG frame, which id skips (`ROQ_QUAD_JPEG`).
    case quadJPEG = 0x1012

    /// A chunk whose data id doesn't read (`ROQ_QUAD_HANG`).
    case quadHang = 0x1013

    /// Mono sound in id's DPCM; the argument is the first sample (`ZA_SOUND_MONO`).
    case soundMono = 0x1020

    /// Stereo sound in id's DPCM; the argument's two bytes start the two channels (`ZA_SOUND_STEREO`).
    case soundStereo = 0x1021

    /// A packet of chunks read together; the argument is how many (`ROQ_PACKET`).
    case packet = 0x1030

    /// The identifier at the start of every RoQ file, which also ends a film where a chunk's would be.
    public static let signature: UInt16 = 0x1084
}
