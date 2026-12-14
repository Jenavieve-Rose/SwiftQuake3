// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport

@testable import Quake3Networking

/// Runs the steps of a capture about channels and connections through the port.
///
/// Both ends are in the replay, and every packet is kept by number so that a later step can deliver it, or deliver it
/// twice or never. Each step gives the rows that id's code wrote for it.
struct ChannelReplay {
    /// The verbs this type runs.
    static let verbs: Set = [
        "channel", "sequences", "send", "sendmore", "receive", "force", "connection", "clientcommand", "servercommand",
        "clientsend", "clientsendmore", "serversend", "serversendmore", "serverreceive", "clientreceive",
    ]

    /// The bare channels, where those with an odd number are a server's.
    private var channels = (0..<4).map { NetworkChannel(end: $0 & 1 == 1 ? .server : .client, port: 0) }

    /// The client's end of the connection with scrambled packets.
    private var client = ClientChannel(version: .version68, port: 0, challenge: 0)

    /// The server's end of it.
    private var server = ServerChannel(version: .version68, port: 0, challenge: 0)

    /// Every packet sent so far.
    private(set) var datagrams: [[UInt8]] = []

    /// Whether the console shows packets and losses.
    private var log = ChannelLog(showsPackets: false, showsDrops: false)

    /// Creates a replay that has sent nothing.
    init() {}

    /// Runs a step.
    ///
    /// - Parameter step: A step with one of ``verbs``.
    /// - Returns: The rows.
    /// - Throws: ``MessageError`` when a message can't be written.
    mutating func run(_ step: ReferenceTrace.Step) throws -> [[String]] {
        switch step.verb {
        case "force":
            let isOn = step.field(1) != "0"
            log = ChannelLog(
                showsPackets: step.field(0) == "showpackets" ? isOn : log.showsPackets,
                showsDrops: step.field(0) == "showdrop" ? isOn : log.showsDrops)
            return []
        case "channel", "sequences", "send", "sendmore", "receive": return runChannel(step)
        case "serverreceive":
            return [Self.receivedRow(server.receive(datagrams[step.number(0)]))]
        case "clientreceive":
            return [Self.receivedRow(client.receive(datagrams[step.number(0)]))]
        default: return try runConnection(step)
        }
    }

    /// Runs a step about a bare channel.
    ///
    /// - Parameter step: The step, whose first field is the channel's number.
    /// - Returns: The rows.
    private mutating func runChannel(_ step: ReferenceTrace.Step) -> [[String]] {
        let slot = step.number(0)
        let end: ConnectionEnd = slot & 1 == 1 ? .server : .client
        switch step.verb {
        case "channel":
            channels[slot] = NetworkChannel(end: end, port: UInt16(truncatingIfNeeded: step.number(1)))
            return []
        case "sequences":
            channels[slot].outgoingSequence = Int32(truncatingIfNeeded: step.number(1))
            channels[slot].incomingSequence = Int32(truncatingIfNeeded: step.number(2))
            return []
        case "receive":
            let packet = Array(datagrams[step.number(1)].dropLast(step.number(2)))
            let arrival = channels[slot].receive(packet)
            let address = NetworkAddress(end == .server ? "10.0.0.2:27961" : "10.0.0.1:27960") ?? .bot
            let text = log.lines(for: arrival, size: packet.count, at: end, from: address)
            var row = Self.receivedRow(arrival)
            if row.count > 2 { row += ["\(channels[slot].incomingSequence)", "\(channels[slot].droppedCount)"] }
            return (text.isEmpty ? [] : [["print", text]]) + [row]
        default:
            do throws(MessageError) {
                let packet =
                    step.verb == "sendmore"
                    ? channels[slot].transmitNextFragment()
                    : try channels[slot].transmit([UInt8](patternOf: step.number(1), seed: step.number(2)))
                let text = packet.map { log.lines(for: $0, from: end) } ?? ""
                return (text.isEmpty ? [] : [["print", text]])
                    + sentRows([packet].compactMap { $0 }, of: channels[slot], showsStart: true)
            } catch {
                let stars = "********************\n"
                return [["print", "\(stars)ERROR: \(error)\n\(stars)"]]
            }
        }
    }

    /// Runs a step that prepares the connection or sends on it.
    ///
    /// - Parameter step: The step.
    /// - Returns: The rows.
    /// - Throws: ``MessageError`` when a message can't be written.
    private mutating func runConnection(_ step: ReferenceTrace.Step) throws -> [[String]] {
        let number = Int32(truncatingIfNeeded: step.number(0))
        switch step.verb {
        case "connection":
            let port = UInt16(truncatingIfNeeded: step.number(1))
            client = ClientChannel(version: .version68, port: port, challenge: number)
            server = ServerChannel(version: .version68, port: port, challenge: number)
            return []
        case "clientcommand":
            client.sentCommands[number] = step.field(1)
            server.lastReceivedCommand = step.field(1)
            return []
        case "servercommand":
            server.sentCommands[number] = step.field(1)
            client.receivedCommands[number] = step.field(1)
            return []
        case "clientsend":
            let message = Self.message(numbers: 3, of: step)
            return sentRows([try client.transmit(message)], of: client.channel)
        case "clientsendmore":
            return sentRows([client.transmitNextFragment()].compactMap { $0 }, of: client.channel)
        case "serversend":
            let message = Self.message(numbers: 1, of: step)
            return sentRows(try server.transmit(message), of: server.channel)
        default:
            return sentRows(try server.transmitNextFragment(), of: server.channel)
        }
    }

    /// Returns a message of a step's numbers and then a made-up body.
    ///
    /// - Parameters:
    ///   - count: How many of the step's fields are numbers. The body's size and seed follow.
    ///   - step: The step.
    /// - Returns: The message, without its end.
    private static func message(numbers count: Int, of step: ReferenceTrace.Step) -> MessageWriter {
        var message = MessageWriter()
        for index in 0..<count { message.write(Int32(truncatingIfNeeded: step.number(index))) }
        message.write(bytes: [UInt8](patternOf: step.number(count), seed: step.number(count + 1)))
        return message
    }

    /// Keeps packets and returns their rows, and one about the channel.
    ///
    /// - Parameters:
    ///   - packets: The packets.
    ///   - channel: The channel they were sent on.
    ///   - showsStart: `true` when the capture has the first bytes of each packet.
    /// - Returns: The rows.
    private mutating func sentRows(
        _ packets: [ChannelPacket], of channel: NetworkChannel, showsStart: Bool = false
    ) -> [[String]] {
        let rows = packets.map(\.bytes).enumerated().map { index, bytes in
            ["datagram", "\(datagrams.count + index)", "\(bytes.count)", bytes.checksum]
                + (showsStart ? [Array(bytes.prefix(16)).hexadecimal] : [])
        }
        datagrams += packets.map(\.bytes)
        return rows + [["unsent", channel.hasUnsentFragments ? "1" : "0", "\(channel.outgoingSequence)"]]
    }

    /// Returns the row about a packet that arrived.
    ///
    /// - Parameter arrival: What the channel made of it.
    /// - Returns: The row.
    private static func receivedRow(_ arrival: ChannelArrival) -> [String] {
        guard case .message(let body) = arrival.outcome else { return ["received", "nothing"] }
        return ["received", "\(body.count)", body.checksum]
    }
}
