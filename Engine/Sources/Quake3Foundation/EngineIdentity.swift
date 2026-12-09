// SPDX-License-Identifier: GPL-2.0-or-later

/// What this engine is and which id Software release it reproduces.
///
/// These values reach other machines (the server info string, the connection handshake, demo file
/// names), so they are fixed by the behaviour target rather than by this port's own version.
public enum EngineIdentity {
    /// The name shown in the window title, the console banner and logs.
    public static let productName = "SwiftQuake3"

    /// The id Software release whose behaviour is the oracle (`Q3_VERSION` in `game/q_shared.h`).
    public static let behaviourTarget = "Q3 1.32b"

    /// The network protocol spoken with servers, clients and demos (`PROTOCOL_VERSION` in
    /// `qcommon/qcommon.h`). Demo files carry it in their extension: `.dm_68`.
    public static let networkProtocolVersion = 68

    /// The one-line banner printed at startup and by `q3tool`.
    public static var banner: String {
        "\(productName) (behaviour target \(behaviourTarget), protocol \(networkProtocolVersion))"
    }
}
