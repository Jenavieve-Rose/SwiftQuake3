// SPDX-License-Identifier: GPL-2.0-or-later

/// The engine's name, and the id Software release and network protocol it reproduces.
///
/// The release and the protocol are fixed by the behaviour target, not by this port's own version, because
/// other machines depend on them: the connection handshake and demo file names carry the protocol. The app
/// and `q3tool` show all three values in ``banner``. It has no cases because it is never instantiated.
///
/// ```swift
/// print(EngineIdentity.banner)
/// // SwiftQuake3 (behaviour target Q3 1.32b, protocol 68)
/// ```
public enum EngineIdentity {
    /// The product's name, shown in the launch window and in ``banner``.
    public static let productName = "SwiftQuake3"

    /// The id Software release whose behaviour is the oracle (`Q3_VERSION` in `game/q_shared.h`).
    public static let behaviourTarget = "Q3 1.32b"

    /// The version of the network protocol the behaviour target speaks (`PROTOCOL_VERSION` in
    /// `qcommon/qcommon.h`).
    ///
    /// Demo files carry it in their extension: `.dm_68`.
    public static let networkProtocolVersion = 68

    /// The one-line description of the engine shown in the launch window and printed by `q3tool`.
    public static var banner: String {
        "\(productName) (behaviour target \(behaviourTarget), protocol \(networkProtocolVersion))"
    }
}
