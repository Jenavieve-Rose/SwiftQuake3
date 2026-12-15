// SPDX-License-Identifier: GPL-2.0-or-later
import Quake3Commands
import Quake3Foundation
import Quake3Networking

extension GameClient {
    /// The most commands one packet carries (`MAX_PACKET_USERCMDS`, `qcommon.h`).
    static let packetCommandLimit: Int32 = 32

    /// The number of joystick axes (`MAX_JOYSTICK_AXIS`, `client.h`).
    static let joystickAxisCount: Int32 = 6

    /// Adds the commands of the movement buttons, the numbered buttons, `centerview` and `+mlook` (`CL_InitInput`).
    ///
    /// - Throws: `EngineError` when the variables can't be made.
    func registerInputCommands() throws(EngineError) {
        shell.addCommand("centerview") { _, client in client.centerView() }
        for button in MovementButton.allCases {
            addButtonCommands(button.rawValue, .movement(button))
        }
        addButtonCommands("attack", .numbered(0))
        for index in 0..<15 { addButtonCommands("button\(index)", .numbered(index)) }
        shell.addCommand("+mlook") { _, client in client.input.isMouseLooking = true }
        shell.addCommand("-mlook") { _, client in
            client.input.isMouseLooking = false
            if client.variables.integer("cl_freelook") == 0 { client.centerView() }
        }
        try variables.register("cl_nodelta", defaultValue: "0")
        try variables.register("cl_debugMove", defaultValue: "0")
    }

    /// Adds the `+` and `-` commands of a button (`IN_KeyDown`, `IN_KeyUp`).
    ///
    /// A key's command names the key and the time; a command typed at the console names neither.
    ///
    /// - Parameters:
    ///   - name: The commands' name after the sign.
    ///   - slot: The button they hold.
    private func addButtonCommands(_ name: String, _ slot: ButtonSlot) {
        shell.addCommand("+\(name)") { arguments, client in
            let key = arguments.count > 1 && !arguments[1].isEmpty ? arguments[1].integerPrefix : -1
            let time = UInt32(bitPattern: arguments.count > 2 ? arguments[2].integerPrefix : 0)
            if !client.input[slot].press(key: key, time: time) { client.print("Three keys down for a button!\n") }
        }
        shell.addCommand("-\(name)") { arguments, client in
            let key = arguments.count > 1 && !arguments[1].isEmpty ? arguments[1].integerPrefix : nil
            let time = UInt32(bitPattern: arguments.count > 2 ? arguments[2].integerPrefix : 0)
            client.input[slot].release(key: key, time: time, frameMilliseconds: client.input.frameMilliseconds)
        }
    }

    /// Points the view straight ahead, as the server sees it (`IN_CenterView`).
    func centerView() {
        level.viewAngles.x = -Float(Double(level.snapshot.player.deltaAngles.x) * (360.0 / 65536))
    }

    /// Passes the mouse to the module that catches keys, or counts it for the next command (`CL_MouseEvent`).
    ///
    /// - Parameters:
    ///   - x: The movement across, in the mouse's own steps.
    ///   - y: The movement down.
    /// - Throws: `EngineError` when a module fails.
    public func mouseEvent(x: Int32, y: Int32) throws(EngineError) {
        if keyCatchers.contains(.userInterface) {
            try callUserInterface(.mouseEvent, x, y)
        } else if keyCatchers.contains(.game) {
            try callClientGame(.mouseEvent, x, y)
        } else {
            level.mouseX[level.mouseIndex] &+= x
            level.mouseY[level.mouseIndex] &+= y
        }
    }

    /// Sets a joystick axis, which holds its value until it changes (`CL_JoystickEvent`).
    ///
    /// - Parameters:
    ///   - axis: The axis, from 0 to 5: side, forward, up, roll, yaw and pitch.
    ///   - value: Its value, from -127 to 127.
    /// - Throws: `EngineError.drop(_:)` for another axis.
    public func joystickEvent(axis: Int32, value: Int32) throws(EngineError) {
        guard axis >= 0, axis < Self.joystickAxisCount else { throw .drop("CL_JoystickEvent: bad axis \(axis)") }
        level.joystickAxes[Int(axis)] = value
    }

    /// Takes what the cgame tells the client each frame: the weapon and how much to slow the mouse when zoomed
    /// (`CL_SetUserCmdValue`).
    ///
    /// - Parameters:
    ///   - weapon: The weapon each command asks for.
    ///   - sensitivity: The factor of the mouse's sensitivity.
    public func setUserCommandValue(weapon: Int32, sensitivity: Float) {
        level.cgameCommandValue = weapon
        level.cgameSensitivity = sensitivity
    }

    /// Makes this frame's command and sends a packet when it's time (`CL_SendCmd`).
    ///
    /// - Throws: `EngineError` when a packet can't be made.
    public func sendCommand() throws(EngineError) {
        guard state >= .connected else { return }
        if isServerRunning, variables.integer("sv_paused") != 0, variables.integer("cl_paused") != 0 { return }
        createNewCommand()
        guard isReadyToSendPacket() else {
            if variables.integer("cl_showSend") != 0 { print(". ") }
            return
        }
        try writePacketNow()
    }

    /// Makes the frame's command, once the level is loaded (`CL_CreateNewCommands`).
    private func createNewCommand() {
        guard state >= .primed else { return }
        input.frameMilliseconds = min(UInt32(bitPattern: eventTime &- input.lastFrameTime), 200)
        input.lastFrameTime = eventTime
        level.commandNumber &+= 1
        level.commands[Int(level.commandNumber) & ClientLevel.commandMask] = createCommand()
    }

    /// Returns `false` if no packet goes this frame: for a demo, before the level loads, or to keep under
    /// `cl_maxpackets`; otherwise, `true` (`CL_ReadyToSendPacket`).
    ///
    /// - Returns: Whether to send.
    private func isReadyToSendPacket() -> Bool {
        if connection.isPlayingDemo || state == .cinematic { return false }
        let isDownloading = !connection.download.temporaryName.isEmpty
        let sinceLast = realTime &- connection.lastPacketSentTime
        if isDownloading, sinceLast < 50 { return false }
        if state != .active, state != .primed, !isDownloading, sinceLast < 1000 { return false }
        guard let address = connection.serverAddress, !Self.isLocalNetwork(address) else { return true }
        let limit = variables.integer("cl_maxpackets")
        if limit < 15 {
            try? setVariable("cl_maxpackets", to: "15")
        } else if limit > 125 {
            try? setVariable("cl_maxpackets", to: "125")
        }
        let sequence = connection.channel?.channel.outgoingSequence ?? 0
        let last = level.sentPackets[Int(sequence &- 1) & ClientLevel.snapshotMask]
        return realTime &- last.realTime >= 1000 / max(variables.integer("cl_maxpackets"), 1)
    }

    /// Returns `true` if an address is on the local network, where packets aren't counted (`Sys_IsLANAddress`);
    /// otherwise, `false`.
    ///
    /// - Parameter address: The address.
    /// - Returns: Whether it is the loopback or a private IPv4 or link-local IPv6 address.
    static func isLocalNetwork(_ address: NetworkAddress) -> Bool {
        switch address {
        case .loopback, .bot: return true
        case .ipv4(let bytes, _):
            return bytes[0] == 127 || bytes[0] == 10 || (bytes[0] == 172 && bytes[1] & 0xf0 == 16)
                || (bytes[0] == 192 && bytes[1] == 168)
        case .ipv6(let bytes, _, _): return bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80
        case .ipv4Broadcast, .ipv6Multicast: return false
        }
    }

    /// Writes and sends the packet of the commands not yet sent, with the reliable commands the server hasn't
    /// acknowledged (`CL_WritePacket`).
    ///
    /// - Throws: `EngineError.drop(_:)` when the packet can't be made.
    func writePacketNow() throws(EngineError) {
        guard !connection.isPlayingDemo, state != .cinematic, var channel = connection.channel,
            let address = connection.serverAddress
        else { return }
        var message = MessageWriter()
        message.write(level.serverID)
        message.write(connection.serverMessageSequence)
        message.write(connection.serverCommandSequence)
        var sequence = connection.reliableAcknowledge &+ 1
        while sequence <= connection.reliableSequence {
            message.write(UInt8(ClientMessageKind.command.rawValue))
            message.write(sequence)
            _ = message.write(connection.reliableCommands[sequence])
            sequence &+= 1
        }
        let duplicates = variables.integer("cl_packetdup")
        if duplicates < 0 {
            try setVariable("cl_packetdup", to: "0")
        } else if duplicates > 5 {
            try setVariable("cl_packetdup", to: "5")
        }
        let old = channel.channel.outgoingSequence &- 1 &- variables.integer("cl_packetdup")
        var count = level.commandNumber &- level.sentPackets[Int(old) & ClientLevel.snapshotMask].commandNumber
        if count > Self.packetCommandLimit {
            count = Self.packetCommandLimit
            print("MAX_PACKET_USERCMDS\n")
        }
        var previous = UserCommand()
        if count >= 1 {
            if variables.integer("cl_showSend") != 0 { print("(\(count))") }
            let isDelta =
                variables.integer("cl_nodelta") == 0 && level.snapshot.isValid && !connection.isDemoWaiting
                && connection.serverMessageSequence == level.snapshot.messageNumber
            message.write(UInt8((isDelta ? ClientMessageKind.move : .moveWithoutDelta).rawValue))
            message.write(UInt8(truncatingIfNeeded: count))
            let key = UserCommand.key(
                checksumFeed: connection.checksumFeed, acknowledgedMessage: connection.serverMessageSequence,
                lastServerCommand: connection.serverCommands[connection.serverCommandSequence])
            for index in 0..<count {
                let command = level.commands[Int(level.commandNumber &- count &+ index &+ 1) & ClientLevel.commandMask]
                message.write(command, from: previous, key: key)
                previous = command
            }
        }
        let slot = Int(channel.channel.outgoingSequence) & ClientLevel.snapshotMask
        level.sentPackets[slot].realTime = realTime
        level.sentPackets[slot].serverTime = previous.serverTime
        level.sentPackets[slot].commandNumber = level.commandNumber
        connection.lastPacketSentTime = realTime
        if variables.integer("cl_showSend") != 0 { print("\(message.count) ") }
        channel.sentCommands = connection.reliableCommands
        channel.receivedCommands = connection.serverCommands
        do throws(MessageError) {
            send(try channel.transmit(message).bytes, to: address)
            while let fragment = channel.transmitNextFragment() {
                printDeveloper("WARNING: #462 unsent fragments (not supposed to happen!)\n")
                send(fragment.bytes, to: address)
            }
        } catch {
            throw .drop("CL_WritePacket: \(error)")
        }
        connection.channel = channel
    }
}
