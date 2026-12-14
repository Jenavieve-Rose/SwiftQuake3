// SPDX-License-Identifier: GPL-2.0-or-later
public import Testing

extension Tag {
    /// The tag for tests that need the player's own Quake III data.
    ///
    /// The tag only labels a test. Add `.enabled(if: RetailData.isAvailable)` so that it is skipped when the
    /// data is absent.
    @Tag public static var retailData: Self

    /// The tag for tests that compare Swift output with a capture from the reference build.
    @Tag public static var parity: Self

    /// The tag for tests that need a Metal device.
    @Tag public static var gpu: Self

    /// The tag for tests that need an audio output device.
    @Tag public static var audioDevice: Self
}
