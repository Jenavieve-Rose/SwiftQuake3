// SPDX-License-Identifier: GPL-2.0-or-later

/// The rooms PHASE's late reverb can sound like, by the names `s_reverbPreset` takes (design doc 12.8).
///
/// Quake III had no reverb; spatial mode adds PHASE's, medium room by default (D-12). The PHASE output maps each
/// case to the engine preset of the same name.
///
/// ```swift
/// ReverbPreset(variable: "largeHall")  // .largeHall
/// ReverbPreset(variable: "garage")     // .mediumRoom
/// ```
public enum ReverbPreset: String, CaseIterable, Sendable {
    /// A small room.
    case smallRoom

    /// A medium room, the default.
    case mediumRoom

    /// A large room.
    case largeRoom

    /// A second large room.
    case largeRoom2

    /// A medium chamber.
    case mediumChamber

    /// A large chamber.
    case largeChamber

    /// A medium hall.
    case mediumHall

    /// A second medium hall.
    case mediumHall2

    /// A third medium hall.
    case mediumHall3

    /// A large hall.
    case largeHall

    /// A second large hall.
    case largeHall2

    /// A cathedral.
    case cathedral

    /// Creates the preset a console value names, in any case; medium room for a name it doesn't know.
    ///
    /// - Parameter variable: The value of `s_reverbPreset`.
    public init(variable: String) {
        self = Self.allCases.first { $0.rawValue.lowercased() == variable.lowercased() } ?? .mediumRoom
    }
}
