// SPDX-License-Identifier: GPL-2.0-or-later
public import Testing

extension Tag {
    /// Needs the player's own Quake III data; skipped when `RetailData.isAvailable` is false.
    @Tag public static var retailData: Self
    /// Compares Swift output with a capture from the reference build.
    @Tag public static var parity: Self
    /// Needs a Metal device.
    @Tag public static var gpu: Self
    /// Needs an audio output device.
    @Tag public static var audioDevice: Self
}
