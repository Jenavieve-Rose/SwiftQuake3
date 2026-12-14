// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Foundation
import Quake3TestSupport
import Testing

@testable import Quake3Networking

/// Tests channels on a network that loses packets, repeats them and changes their order (T6.4), and both ends of a
/// connection together.
@Suite("Channels")
struct ChannelTests {
    /// A packet on its way, with the moment it arrives.
    private struct Transit {
        /// The packet.
        var bytes: [UInt8]

        /// The moment.
        var arrival: Int
    }

    /// Returns every packet of a message.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - channel: The channel to send it on.
    /// - Returns: The packets in order.
    /// - Throws: ``MessageError`` when the message is too long.
    private static func packets(of message: [UInt8], on channel: inout NetworkChannel) throws -> [[UInt8]] {
        var packets = [try channel.transmit(message).bytes]
        while let packet = channel.transmitNextFragment() { packets.append(packet.bytes) }
        return packets
    }

    @Test("What arrives over a bad network is whole, in order and never twice", arguments: 1...8)
    func badNetwork(seed: UInt64) throws {
        var generator = SeededGenerator(seed: seed)
        var sender = NetworkChannel(end: .client, port: 1)
        var receiver = NetworkChannel(end: .server, port: 1)
        var messages: [[UInt8]] = []
        var network: [Transit] = []
        for index in 0..<300 {
            let size = [10, 1299, 1300, 2600, 5000].randomElement(using: &generator) ?? 0
            messages.append([UInt8](patternOf: size, seed: index))
            for (part, packet) in try Self.packets(of: messages[index], on: &sender).enumerated() {
                for _ in 0..<([0, 1, 1, 1, 1, 1, 1, 1, 1, 2].randomElement(using: &generator) ?? 1) {
                    let delay = [0, 0, 0, 0, 0, 0, 3, 40].randomElement(using: &generator) ?? 0
                    network.append(Transit(bytes: packet, arrival: index * 10 + part + delay))
                }
            }
        }
        network.sort { $0.arrival < $1.arrival }
        var lastNumber = 0
        var arrivedCount = 0
        for transit in network {
            let arrival = receiver.receive(transit.bytes)
            guard case .message(let body) = arrival.outcome, let header = arrival.header else { continue }
            let number = Int(header.sequence)
            #expect(number > lastNumber)
            #expect(Int(arrival.droppedCount) == number - lastNumber - 1)
            #expect(body == messages[number - 1])
            lastNumber = number
            arrivedCount += 1
        }
        #expect(arrivedCount > 150)
        #expect(arrivedCount < 300)
    }

    @Test("Messages up to 16,384 bytes pass in packets of at most 1,400, with 1,300 bytes each")
    func limits() throws {
        #expect(NetworkChannel.maximumPacketSize == 1400)
        #expect(NetworkChannel.fragmentSize == 1300)
        for checksumKey in [nil, 77] as [Int32?] {
            var sender = NetworkChannel(end: .client, port: 1, checksumKey: checksumKey)
            var receiver = NetworkChannel(end: .server, port: 1, checksumKey: checksumKey)
            let message = [UInt8](patternOf: 16384, seed: 0)
            let packets = try Self.packets(of: message, on: &sender)
            #expect(packets.count == 13)
            #expect(packets.allSatisfy { $0.count <= 1400 })
            let outcomes = packets.map { receiver.receive($0).outcome }
            #expect(outcomes.dropLast().allSatisfy { $0 == .incomplete })
            #expect(outcomes.last == .message(message))
            #expect(throws: MessageError.tooLong(16385)) { try sender.transmit(message + [0]) }
        }
    }

    @Test("Parts that claim more than a message can hold are refused, and so are short packets")
    func madeUpPackets() {
        var receiver = NetworkChannel(end: .client, port: 1)
        let part = [UInt8](repeating: 1, count: 1300)
        for index in 0..<12 {
            let header = ChannelHeader(sequence: 5, fragment: .init(start: index * 1300, count: 1300))
            #expect(receiver.receive(header.packet(body: part, port: nil, checksumKey: nil)).outcome == .incomplete)
        }
        let last = ChannelHeader(sequence: 5, fragment: .init(start: 15600, count: 1300))
        #expect(
            receiver.receive(last.packet(body: part, port: nil, checksumKey: nil)).outcome
                == .refused(.illegalFragmentLength))
        let negative = ChannelHeader(sequence: 6, fragment: .init(start: 0, count: -1))
        #expect(
            receiver.receive(negative.packet(body: part, port: nil, checksumKey: nil)).outcome
                == .refused(.illegalFragmentLength))
        let whole = last.packet(body: [], port: nil, checksumKey: nil)
        for count in 0..<whole.count {
            #expect(receiver.receive(Array(whole.prefix(count))).outcome == .refused(.malformed))
        }
        #expect(receiver.incomingSequence == 0)
    }

    @Test("Both ends of a connection read each other's messages", arguments: NetworkProtocol.allCases)
    func connection(version: NetworkProtocol) throws {
        var client = ClientChannel(version: version, port: 4242, challenge: -99)
        var server = ServerChannel(version: version, port: 4242, challenge: -99)
        for number in 1...100 as ClosedRange<Int32> {
            // Each end says which of the other's commands it has; the scrambles depend on it.
            client.sentCommands[number] = "say \(number) 100%"
            server.lastReceivedCommand = "say \(number) 100."
            server.sentCommands[number] = "cs \(number) caf\u{E9}"
            client.receivedCommands[number] = "cs \(number) caf."
            let body = [UInt8](patternOf: Int(number) * 40, seed: 3)
            var request = MessageWriter()
            for value in [7, number, number] { request.write(value) }
            request.write(bytes: body)
            var packets = [try client.transmit(request)]
            while let packet = client.transmitNextFragment() { packets.append(packet) }
            #expect(NetworkChannel.port(of: packets[0].bytes) == 4242)
            let requests = packets.map { server.receive($0.bytes).outcome }
            try expect(requests.last, numbers: [7, number, number], body: body, end: ClientMessageKind.end.rawValue)

            var reply = MessageWriter()
            reply.write(number)
            reply.write(bytes: body)
            packets = try server.transmit(reply)
            while server.channel.hasUnsentFragments { packets += try server.transmitNextFragment() }
            let replies = packets.map { client.receive($0.bytes).outcome }
            try expect(replies.last, numbers: [number], body: body, end: ServerMessageKind.end.rawValue)
        }
    }

    /// Checks a message that arrived.
    ///
    /// - Parameters:
    ///   - outcome: What the channel made of the last packet.
    ///   - numbers: The numbers the message starts with.
    ///   - body: The bytes after them.
    ///   - end: The kind of part that ends it.
    /// - Throws: An error when the message doesn't have all of it.
    private func expect(
        _ outcome: ChannelArrival.Outcome?, numbers: [Int32], body: [UInt8], end: UInt8
    ) throws {
        guard case .message(let bytes) = outcome else {
            Issue.record("no message: \(String(describing: outcome))")
            return
        }
        var reader = MessageReader(bytes)
        for number in numbers { #expect(try reader.read() == number) }
        #expect(try reader.readBytes(body.count) == body)
        #expect(try reader.read() == end)
    }

    @Test("The last 64 commands are kept, whatever the sign of their numbers")
    func reliableCommands() {
        var commands = ReliableCommands()
        for number in 1...65 as ClosedRange<Int32> { commands[number] = "\(number)" }
        #expect(commands[2] == "2")
        #expect(commands[65] == "65")
        #expect(commands[1] == "65")
        #expect(commands[-63] == "65")
        commands[3] = String(repeating: "x", count: 2000)
        #expect(commands[3].count == 1023)
    }

    @Test("A message that is too long is refused at once, and the one on its way still arrives")
    func tooLongBehindAnother() throws {
        var client = ClientChannel(version: .version68, port: 1, challenge: 5)
        var server = ServerChannel(version: .version68, port: 1, challenge: 5)
        var message = MessageWriter(mode: .bytes)
        message.write(bytes: [UInt8](patternOf: 1999, seed: 0))
        #expect(client.receive(try server.transmit(message)[0].bytes).outcome == .incomplete)
        #expect(server.channel.unsentByteCount == 700)
        var long = MessageWriter(mode: .bytes, capacity: 20000)
        long.write(bytes: [UInt8](patternOf: 17000, seed: 0))
        #expect(throws: MessageError.tooLong(17001)) { try server.transmit(long) }
        let last = try server.transmitNextFragment()
        #expect(last.count == 1)
        guard case .message(let body) = client.receive(last[0].bytes).outcome else {
            Issue.record("no message")
            return
        }
        #expect(body.count == 2000)
    }

    @Test("A packet too short for a port identifier has none")
    func shortPort() {
        #expect(NetworkChannel.port(of: [0, 0, 0, 0, 0x34]) == nil)
        #expect(NetworkChannel.port(of: [0, 0, 0, 0, 0x34, 0x12]) == 0x1234)
    }

    @Test("A message that waits goes out right after the last part of the one before")
    func waitingMessages() throws {
        var client = ClientChannel(version: .version68, port: 1, challenge: 5)
        var server = ServerChannel(version: .version68, port: 1, challenge: 5)
        var received: [Int32] = []
        for (number, size) in [(1, 2000), (2, 10), (3, 10)] as [(Int32, Int)] {
            var message = MessageWriter()
            message.write(number)
            message.write(bytes: [UInt8](patternOf: size, seed: 0))
            for packet in try server.transmit(message) {
                guard case .message(let body) = client.receive(packet.bytes).outcome else { continue }
                var reader = MessageReader(body)
                received.append(try reader.read())
            }
        }
        #expect(server.channel.unsentByteCount == 0)
        // id sends the second only with the next long message, when it is older than the third.
        #expect(received == [1, 2, 3])
        #expect(try server.transmitNextFragment().isEmpty)
    }

    @Test("A connection ends with the last number that has no bit for parts")
    func lastSequence() throws {
        var sender = NetworkChannel(end: .server, port: 1)
        var receiver = NetworkChannel(end: .client, port: 1)
        sender.outgoingSequence = .max
        #expect(receiver.receive(try sender.transmit([1]).bytes).outcome == .message([1]))
        #expect(receiver.incomingSequence == .max)
        #expect(sender.outgoingSequence == .min)
        let next = receiver.receive(try sender.transmit([1, 2, 3, 4]).bytes)
        #expect(next.outcome == .refused(.outOfOrder(last: .max)))
    }
}
