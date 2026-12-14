// SPDX-License-Identifier: GPL-2.0-or-later
public import Quake3Foundation

/// A client's request to join a server (`CL_CheckForResend` in `cl_main.c`, `SV_DirectConnect` in `sv_client.c`).
///
/// It is the player's user information with three more keys, which is compressed in the packet.
///
/// ```swift
/// let request = ConnectionRequest(userInfo: info, version: 68, port: 4242, challenge: response.challenge)
/// ```
public struct ConnectionRequest: Equatable, Sendable {
    /// The user information with the keys `protocol`, `qport` and `challenge`.
    public let info: InfoString

    /// Creates a request from what arrived.
    ///
    /// - Parameter info: The user information with the three keys. Any can be missing.
    public init(info: InfoString) {
        self.info = info
    }

    /// Creates a request.
    ///
    /// A key that the user information has no room for is left out, as id's client does, and the server then refuses.
    ///
    /// - Parameters:
    ///   - userInfo: The player's user information.
    ///   - version: The version of the protocol.
    ///   - port: The client's port identifier.
    ///   - challenge: The number the server gave.
    public init(userInfo: InfoString, version: Int32, port: UInt16, challenge: Int32) {
        var info = userInfo
        for (key, value) in [("protocol", "\(version)"), ("qport", "\(port)"), ("challenge", "\(challenge)")] {
            try? info.setValue(value, forKey: key)
        }
        self.info = info
    }

    /// The version of the client's protocol, 0 when it didn't say.
    ///
    /// - Complexity: O(*n*), where *n* is the length of ``info``.
    public var version: Int32 { number("protocol") }

    /// The client's port identifier.
    ///
    /// - Complexity: O(*n*), where *n* is the length of ``info``.
    public var port: UInt16 { UInt16(truncatingIfNeeded: number("qport")) }

    /// The number that the client says it got.
    ///
    /// - Complexity: O(*n*), where *n* is the length of ``info``.
    public var challenge: Int32 { number("challenge") }

    /// Returns a key's value as a number.
    ///
    /// - Parameter key: The key.
    /// - Returns: The number, 0 when there is none.
    private func number(_ key: String) -> Int32 { info.value(forKey: key)?.integerPrefix ?? 0 }
}
