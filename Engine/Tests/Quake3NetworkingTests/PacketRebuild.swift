// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3Networking

/// Makes a captured packet again from the values in it, for tests.
///
/// It has no cases because it is never instantiated.
enum PacketRebuild {
    /// Returns the packet that the port makes from what a packet says.
    ///
    /// Requests to join and server facts are put together key by key, so that their order is tested too.
    ///
    /// - Parameters:
    ///   - packet: A captured packet.
    ///   - sender: The end that sent it.
    /// - Returns: The port's packet, or `nil` when the port doesn't know the captured one.
    static func packet(from packet: [UInt8], sender: ConnectionEnd) -> [UInt8]? {
        guard let message = ConnectionlessMessage(packet: packet, from: sender) else { return nil }
        switch message {
        case .connectionRequest(let request):
            var userInfo = request.info
            for key in ["protocol", "qport", "challenge"] { userInfo.removeValue(forKey: key) }
            let rebuilt = ConnectionRequest(
                userInfo: userInfo, version: request.version, port: request.port, challenge: request.challenge)
            return ConnectionlessMessage.connectionRequest(rebuilt).packet
        case .information(let info):
            return ConnectionlessMessage.information(ServerInformation(info: info).info).packet
        default:
            return message.packet
        }
    }
}
