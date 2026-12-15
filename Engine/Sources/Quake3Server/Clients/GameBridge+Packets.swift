// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Game
import Quake3Networking
import Quake3VM

/// The packets that reach the server, and the ones it sends its clients (`SV_PacketEvent` and
/// `SV_ConnectionlessPacket`, `sv_main.c`; `SV_Netchan_Transmit`, `sv_net_chan.c`).
extension GameBridge {
    /// Handles a packet that reached the server (`SV_PacketEvent`).
    ///
    /// A packet outside a channel is a request. A packet in a channel goes to the client whose address and port
    /// identifier it has; a packet from an address the server doesn't know is answered with `disconnect`. A
    /// dropped client's channel still takes its packets, but nothing in them is carried out.
    ///
    /// ```swift
    /// try bridge.receive(packet, from: .loopback, in: &game)
    /// ```
    ///
    /// - Parameters:
    ///   - packet: The packet as it came.
    ///   - address: Where it came from.
    ///   - game: The game module, which the packet may call.
    /// - Throws: `EngineError` when the module fails, or for an error that ends the level.
    func receive<Game: GameModule & ~Copyable>(_ packet: [UInt8], from address: NetworkAddress, in game: inout Game)
        throws(EngineError)
    {
        if ConnectionlessMessage.isConnectionless(packet) {
            try receiveConnectionless(packet, from: address, in: &game)
            return
        }
        // id reads past the end of a short packet as −1, whose low 16 bits are all set.
        let port = NetworkChannel.port(of: packet) ?? .max
        guard
            let client = clients.indices.first(where: {
                clients[$0].connection != .free && clients[$0].address.hasSameHost(as: address)
                    && clients[$0].channel.channel.port == port
            })
        else {
            send(.disconnection, to: address)
            return
        }
        if clients[client].address != address {
            print("SV_PacketEvent: fixing up a translated port\n")
            clients[client].address = address
        }
        guard case .message(let body) = clients[client].channel.receive(packet).outcome,
            clients[client].connection != .zombie
        else { return }
        clients[client].lastPacketTime = time
        try execute(body, from: client, in: &game)
    }

    /// Handles a request from outside a channel (`SV_ConnectionlessPacket`).
    ///
    /// Only `connect` is answered here. A `disconnect` is passed over, as id does: a client that starts a server
    /// of its own may still hear from the last one. Phase 15 answers challenges (15.2), information and status
    /// (15.3) and remote commands (15.5); this port never answers `ipAuthorize`, which only id's CD-key server
    /// sent.
    ///
    /// - Parameters:
    ///   - packet: The packet, which starts with four bytes of 255.
    ///   - address: Where it came from.
    ///   - game: The game module, which a connection calls.
    /// - Throws: `EngineError` when the module fails, or for an error that ends the level.
    private func receiveConnectionless<Game: GameModule & ~Copyable>(
        _ packet: [UInt8], from address: NetworkAddress, in game: inout Game
    ) throws(EngineError) {
        var reader = MessageReader(Array(packet.dropFirst(4)), mode: .bytes)
        let line = reader.readLine()
        let word = CommandArguments(tokenizing: line)[0]
        printDeveloper("SV packet \(address) : \(word)\n")
        switch ConnectionlessMessage(packet: packet, from: .client) {
        case .connectionRequest(let request): try connect(request, from: address, in: &game)
        case .disconnection, .challengeRequest, .informationRequest, .statusRequest, .remoteCommand: break
        default:
            guard word.lowercasedASCII != "ipauthorize" else { return }
            printDeveloper("bad connectionless packet from \(address):\n\(line)\n")
        }
    }

    /// Sends a packet outside a channel (`NET_OutOfBandPrint`, `net_chan.c`).
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - address: Where it goes.
    func send(_ message: ConnectionlessMessage, to address: NetworkAddress) {
        send(ServerPacket(address: address, bytes: message.packet))
    }

    /// Sends a message on a client's channel, after the messages still waiting (`SV_Netchan_Transmit`).
    ///
    /// The channel adds the end byte, scrambles the message with the client's last command and cuts a long one
    /// into fragments; the first fragment goes now, the rest with the frames that follow.
    ///
    /// A message too long for a packet is not sent, and a warning says so. id writes as much as fits and sends a
    /// broken message (Reference/DIFFERENCES.md).
    ///
    /// - Parameters:
    ///   - message: The message, without its end byte.
    ///   - client: The client's number.
    func transmit(_ message: MessageWriter, to client: Int) {
        do {
            for packet in try clients[client].channel.transmit(message) {
                send(ServerPacket(address: clients[client].address, bytes: packet.bytes))
            }
        } catch {
            print("WARNING: message overflowed for \(clients[client].name): \(error)\n")
        }
    }

    /// Sends the next fragment of a long message on a client's channel, and the message that waited for it
    /// (`SV_Netchan_TransmitNextFragment`).
    ///
    /// - Parameter client: The client's number.
    func transmitNextFragment(to client: Int) {
        do {
            for packet in try clients[client].channel.transmitNextFragment() {
                send(ServerPacket(address: clients[client].address, bytes: packet.bytes))
            }
        } catch {
            print("WARNING: message overflowed for \(clients[client].name): \(error)\n")
        }
    }
}

extension MessageReader {
    /// Reads a number of 32 bits, or −1 when the message has ended, as id's `MSG_ReadLong` does.
    ///
    /// - Returns: The number.
    mutating func readLongOrEnd() -> Int32 { (try? read()) ?? -1 }

    /// Reads a byte, or −1 when the message has ended, as id's `MSG_ReadByte` does.
    ///
    /// - Returns: The byte as a number from 0 to 255, or −1.
    mutating func readByteOrEnd() -> Int32 { (try? read() as UInt8).map(Int32.init) ?? -1 }
}
